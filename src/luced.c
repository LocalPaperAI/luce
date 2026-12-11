/*
 * luced — luce: Hyundai IONIQ 6 Gen5W_L Reactive Ambient Light Daemon
 *
 * Reads:
 *   1. Vehicle speed via System D-Bus (com.lge.car.micom /Ihu NotifySpeedValueEvent)
 *      with automatic SocketCAN fallback (can0 ID 0x1AB CLU_DisSpdVal).
 *   2. Real-time PCM audio via lock-free SHM ring (/dev/shm/ambient_pcm_ring)
 *      fed by libasound_module_pcm_tap.so (ALSA extplug on main_48k).
 *   3. Passive BCM ambient state feedback via SocketCAN (0x455 & 0x3FD) and
 *      AppSetup QML bridge reports (/report).
 *
 * Drives:
 *   Sanctioned AppSetup QML modelUsm bridge polling http://127.0.0.1:8790/cmd.
 *   AppSetup executes its own native modelUsm setters (0x4AD / 0x05F + 120ms
 *   idle reset frame) — zero access-control bypass and zero identity spoofing.
 *
 * Built-in BCM EEPROM wear protection:
 *   OEM CAN 0x4AD / 0x05F writes are persistent USM setting updates.
 *   Default "safe" profile enforces >= 2000ms per-zone cooldown, color-distance
 *   hysteresis, speed hysteresis, and a rolling hourly TX budget.
 */

#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <net/if.h>
#include <netinet/in.h>
#include <poll.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#ifdef __linux__
#include <linux/can.h>
#include <linux/can/raw.h>
#endif

#ifndef NO_DBUS
#include "dbus_min.h"
#endif

#include "ambient_shm.h"
#include "palette.h"

#define DEFAULT_PORT            8790
#define TICK_MS                 25      /* 40 Hz audio DSP + event loop */
#define AUDIO_ACTIVE_HOLD_MS    2500
#define USER_BUSY_HOLD_MS       3500
#define MAX_HOURLY_RING         8192

typedef enum {
    MODE_OFF   = 0,
    MODE_SPEED = 1,
    MODE_MUSIC = 2,
    MODE_DUAL  = 3
} sync_mode_t;

typedef enum {
    PROFILE_SAFE     = 0,
    PROFILE_BALANCED = 1,
    PROFILE_PULSE    = 2
} wear_profile_t;

typedef struct {
    /* Configuration */
    sync_mode_t mode;
    wear_profile_t profile;
    int bright_sync;
    int min_bright;
    int max_bright;
    uint64_t min_interval_ms;
    float speed_hysteresis_kmh;
    int rgb_dist_sq_thresh;
    int max_tx_per_hour;

    /* Speed state */
    float speed_kmh;
    float dbus_speed_kmh;
    float can_speed_kmh;
    uint64_t dbus_speed_ms;
    uint64_t can_speed_ms;
    int sim_speed_active;
    float sim_speed_kmh;
    const char *speed_source;

    /* Audio DSP state */
    ambient_shm_t *shm;
    uint64_t slot_read_pos[AMBIENT_MAX_SLOTS];
    uint32_t slot_gen[AMBIENT_MAX_SLOTS];
    float lp_bass;
    float lp_mid;
    float agc_peak;
    float bass_avg;
    float energy_ema;
    float bass_ema;
    float mid_ema;
    float high_ema;
    int beat_flag;
    uint64_t last_beat_ms;
    uint64_t last_audio_ms;
    int audio_active;
    uint64_t audio_frames_total;

    /* Bridge / OEM state snapshot */
    int bridge_seen;
    uint64_t bridge_last_ms;
    int color_mode; /* 1 = IONIQ 6 New HMC (LUT_9f3ca0), 0 = Legacy (LUT_9f39a0) */
    int orig_captured;
    int orig_upper;
    int orig_lower;
    int orig_single;
    int orig_bright;
    int drive_link;
    uint64_t user_busy_until_ms;

    /* BCM CAN passive feedback (0x455 / 0x3FD) */
    int bcm_seen;
    uint8_t bcm_upper_rgb[3];
    uint8_t bcm_lower_rgb[3];
    int bcm_bright;
    int bcm_dual_mode;

    /* Output command state sent to AppSetup QML bridge */
    uint64_t cmd_seq;
    int cmd_active;
    int cmd_restore;
    int cmd_upper;
    int cmd_lower;
    int cmd_bright;
    int cmd_apply_bright;

    /* Rate limiter / wear counters */
    int last_sent_upper;
    int last_sent_lower;
    int last_sent_bright;
    float last_sent_speed;
    uint64_t last_upper_tx_ms;
    uint64_t last_lower_tx_ms;
    uint64_t last_bright_tx_ms;
    uint64_t tx_count_upper;
    uint64_t tx_count_lower;
    uint64_t tx_count_bright;
    uint64_t tx_rate_limited;
    uint64_t hourly_tx_ms[MAX_HOURLY_RING];
    uint32_t hourly_head;
    uint32_t hourly_count;
} app_state_t;

static volatile sig_atomic_t g_stop = 0;

static void on_signal(int sig) {
    (void)sig;
    g_stop = 1;
}

static uint64_t now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000ULL + (uint64_t)(ts.tv_nsec / 1000000ULL);
}

static uint64_t now_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

static const char *mode_name(sync_mode_t m) {
    switch (m) {
        case MODE_OFF:   return "off";
        case MODE_SPEED: return "speed";
        case MODE_MUSIC: return "music";
        case MODE_DUAL:  return "dual";
    }
    return "off";
}

static const char *profile_name(wear_profile_t p) {
    switch (p) {
        case PROFILE_SAFE:     return "safe";
        case PROFILE_BALANCED: return "balanced";
        case PROFILE_PULSE:    return "pulse";
    }
    return "safe";
}

static void apply_profile(app_state_t *st, wear_profile_t p) {
    st->profile = p;
    switch (p) {
        case PROFILE_SAFE:
            st->min_interval_ms      = 2000;
            st->speed_hysteresis_kmh = 5.0f;
            st->rgb_dist_sq_thresh   = 1600;
            st->max_tx_per_hour      = 1800;
            break;
        case PROFILE_BALANCED:
            st->min_interval_ms      = 1000;
            st->speed_hysteresis_kmh = 4.0f;
            st->rgb_dist_sq_thresh   = 900;
            st->max_tx_per_hour      = 3600;
            break;
        case PROFILE_PULSE:
            st->min_interval_ms      = 400;
            st->speed_hysteresis_kmh = 3.0f;
            st->rgb_dist_sq_thresh   = 400;
            st->max_tx_per_hour      = 7200;
            break;
    }
}

/* Count TX events in the trailing 3600s window */
static int hourly_tx_count(app_state_t *st, uint64_t t_ms) {
    int count = 0;
    uint32_t n = st->hourly_count < MAX_HOURLY_RING ? st->hourly_count : MAX_HOURLY_RING;
    for (uint32_t i = 0; i < n; i++) {
        uint64_t ts = st->hourly_tx_ms[i];
        if (ts > 0 && t_ms >= ts && (t_ms - ts) < 3600000ULL) {
            count++;
        }
    }
    return count;
}

static void record_hourly_tx(app_state_t *st, uint64_t t_ms) {
    st->hourly_tx_ms[st->hourly_head] = t_ms;
    st->hourly_head = (st->hourly_head + 1u) % MAX_HOURLY_RING;
    if (st->hourly_count < MAX_HOURLY_RING) {
        st->hourly_count++;
    }
}

/* ---------------------- Shared Memory Audio Tap ---------------------- */

static ambient_shm_t *open_audio_shm(const char *path) {
    int fd = open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0666);
    if (fd < 0) {
        return NULL;
    }
    (void)fchmod(fd, 0666);
    struct stat st;
    if (fstat(fd, &st) != 0) {
        close(fd);
        return NULL;
    }
    if ((size_t)st.st_size < sizeof(ambient_shm_t)) {
        if (ftruncate(fd, (off_t)sizeof(ambient_shm_t)) != 0) {
            close(fd);
            return NULL;
        }
    }
    void *mem = mmap(NULL, sizeof(ambient_shm_t), PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    close(fd);
    if (mem == MAP_FAILED) {
        return NULL;
    }
    ambient_shm_t *shm = (ambient_shm_t *)mem;
    if (shm->magic != AMBIENT_SHM_MAGIC || shm->version != AMBIENT_SHM_VERSION) {
        shm->version     = AMBIENT_SHM_VERSION;
        shm->max_slots   = AMBIENT_MAX_SLOTS;
        shm->ring_frames = AMBIENT_RING_FRAMES;
        atomic_thread_fence(memory_order_release);
        shm->magic       = AMBIENT_SHM_MAGIC;
    }
    return shm;
}

static void process_audio_dsp(app_state_t *st, uint64_t t_ms) {
    if (!st->shm || st->shm->magic != AMBIENT_SHM_MAGIC) {
        st->audio_active = 0;
        return;
    }

    uint64_t t_ns = now_ns();
    float mix_buf[2048];
    uint32_t max_frames = 0;
    uint32_t sample_rate = 48000;
    memset(mix_buf, 0, sizeof(mix_buf));

    for (int s = 0; s < AMBIENT_MAX_SLOTS; s++) {
        ambient_slot_t *slot = &st->shm->slots[s];
        uint32_t owner = atomic_load_explicit(&slot->owner_pid, memory_order_relaxed);
        if (owner == 0) {
            continue;
        }
        uint64_t last_ns = atomic_load_explicit(&slot->last_write_ns, memory_order_relaxed);
        if (t_ns > last_ns && (t_ns - last_ns) > 500000000ULL) {
            continue; /* slot inactive > 500ms */
        }

        uint32_t gen = atomic_load_explicit(&slot->generation, memory_order_acquire);
        uint64_t wpos = atomic_load_explicit(&slot->write_frames, memory_order_acquire);

        if (gen != st->slot_gen[s] || wpos < st->slot_read_pos[s]) {
            st->slot_gen[s] = gen;
            st->slot_read_pos[s] = (wpos > 1024) ? (wpos - 1024) : 0;
        }

        uint64_t avail = wpos - st->slot_read_pos[s];
        if (avail == 0) {
            continue;
        }
        if (avail > AMBIENT_RING_FRAMES - 64) {
            /* Producer wrapped ahead; jump to most recent frames */
            st->slot_read_pos[s] = wpos - 1024;
            avail = 1024;
        }
        if (avail > 2048) {
            st->slot_read_pos[s] = wpos - 2048;
            avail = 2048;
        }

        if (slot->sample_rate >= 8000 && slot->sample_rate <= 192000) {
            sample_rate = slot->sample_rate;
        }

        uint64_t rpos = st->slot_read_pos[s];
        for (uint64_t i = 0; i < avail; i++) {
            uint32_t idx = (uint32_t)((rpos + i) & AMBIENT_RING_MASK);
            float l = (float)slot->pcm[idx * 2] * (1.0f / 32768.0f);
            float r = (float)slot->pcm[idx * 2 + 1] * (1.0f / 32768.0f);
            mix_buf[i] += 0.5f * (l + r);
        }
        st->slot_read_pos[s] = wpos;
        st->audio_frames_total += avail;
        if (avail > max_frames) {
            max_frames = (uint32_t)avail;
        }
    }

    if (max_frames == 0) {
        /* Gentle decay while between periods or paused */
        st->energy_ema *= 0.92f;
        st->bass_ema   *= 0.92f;
        st->mid_ema    *= 0.92f;
        st->high_ema   *= 0.92f;
        st->beat_flag   = 0;
        if (t_ms > st->last_audio_ms + AUDIO_ACTIVE_HOLD_MS) {
            st->audio_active = 0;
        }
        return;
    }

    /* 1-pole RC low-pass alphas for 180 Hz (bass) and 2400 Hz (mid/high split) */
    const float dt = 1.0f / (float)sample_rate;
    const float rc_bass = 1.0f / (2.0f * 3.14159265f * 180.0f);
    const float rc_mid  = 1.0f / (2.0f * 3.14159265f * 2400.0f);
    const float a_bass  = dt / (rc_bass + dt);
    const float a_mid   = dt / (rc_mid + dt);

    double sum_tot = 0.0, sum_bass = 0.0, sum_mid = 0.0, sum_high = 0.0;
    float lpb = st->lp_bass;
    float lpm = st->lp_mid;

    for (uint32_t i = 0; i < max_frames; i++) {
        float x = mix_buf[i];
        if (x > 1.0f) x = 1.0f;
        if (x < -1.0f) x = -1.0f;
        lpb += a_bass * (x - lpb);
        lpm += a_mid  * (x - lpm);
        float bass = lpb;
        float mid  = lpm - lpb;
        float high = x - lpm;

        sum_tot  += (double)x * x;
        sum_bass += (double)bass * bass;
        sum_mid  += (double)mid * mid;
        sum_high += (double)high * high;
    }
    st->lp_bass = lpb;
    st->lp_mid  = lpm;

    float inv_n    = 1.0f / (float)max_frames;
    float rms_tot  = sqrtf((float)(sum_tot * inv_n));
    float rms_bass = sqrtf((float)(sum_bass * inv_n));
    float rms_mid  = sqrtf((float)(sum_mid * inv_n));
    float rms_high = sqrtf((float)(sum_high * inv_n));

    if (rms_tot > 0.004f) { /* above ~ -48 dBFS noise floor */
        st->last_audio_ms = t_ms;
        st->audio_active  = 1;
    } else if (t_ms > st->last_audio_ms + AUDIO_ACTIVE_HOLD_MS) {
        st->audio_active  = 0;
    }

    /* Adaptive AGC peak tracker (accounts for ~3x RMS-to-peak crest factor in music) */
    if (rms_tot > st->agc_peak) {
        st->agc_peak += 0.18f * (rms_tot - st->agc_peak);
    } else {
        st->agc_peak += 0.012f * (rms_tot - st->agc_peak);
    }
    if (st->agc_peak < 0.03f) {
        st->agc_peak = 0.03f;
    }

    float norm_scale = 1.0f / (st->agc_peak * 0.70f);
    float e_n = fminf(1.0f, rms_tot  * norm_scale);
    float b_n = fminf(1.0f, rms_bass * norm_scale * 1.35f);
    float m_n = fminf(1.0f, rms_mid  * norm_scale * 1.30f);
    float h_n = fminf(1.0f, rms_high * norm_scale * 1.65f);

    /* Smooth envelopes */
    st->energy_ema += 0.38f * (e_n - st->energy_ema);
    st->bass_ema   += 0.42f * (b_n - st->bass_ema);
    st->mid_ema    += 0.32f * (m_n - st->mid_ema);
    st->high_ema   += 0.35f * (h_n - st->high_ema);

    /* Bass onset / beat detection with 220ms refractory window */
    st->bass_avg += 0.06f * (b_n - st->bass_avg);
    if (b_n > 0.18f && b_n > st->bass_avg * 1.25f && (t_ms - st->last_beat_ms) > 220) {
        st->beat_flag    = 1;
        st->last_beat_ms = t_ms;
    } else if ((t_ms - st->last_beat_ms) > 180) {
        st->beat_flag = 0;
    }
}

/* ---------------------- System D-Bus Speed Reader ---------------------- */

#ifndef NO_DBUS
static DBusConnection *dbus_try_connect(void) {
    DBusError err;
    dbus_error_init(&err);
    DBusConnection *conn = dbus_bus_get(DBUS_BUS_SYSTEM, &err);
    if (dbus_error_is_set(&err) || !conn) {
        dbus_error_free(&err);
        return NULL;
    }
    dbus_bus_add_match(
        conn,
        "type='signal',interface='com.lge.car.micom.ihu',member='NotifySpeedValueEvent'",
        &err);
    if (dbus_error_is_set(&err)) {
        dbus_error_free(&err);
    }
    dbus_connection_flush(conn);
    return conn;
}

static void poll_dbus_speed(DBusConnection **connp, app_state_t *st, uint64_t t_ms) {
    if (!*connp) {
        static uint64_t last_retry_ms = 0;
        if (t_ms - last_retry_ms > 3000) {
            last_retry_ms = t_ms;
            *connp = dbus_try_connect();
        }
        return;
    }

    if (!dbus_connection_read_write(*connp, 0)) {
        dbus_connection_unref(*connp);
        *connp = NULL;
        return;
    }

    DBusMessage *msg = NULL;
    while ((msg = dbus_connection_pop_message(*connp)) != NULL) {
        if (dbus_message_is_signal(msg, "com.lge.car.micom.ihu", "NotifySpeedValueEvent")) {
            DBusMessageIter iter;
            if (dbus_message_iter_init(msg, &iter) &&
                dbus_message_iter_get_arg_type(&iter) == DBUS_TYPE_ARRAY &&
                dbus_message_iter_get_element_type(&iter) == DBUS_TYPE_BYTE) {
                DBusMessageIter sub;
                dbus_message_iter_recurse(&iter, &sub);
                const uint8_t *bytes = NULL;
                int len = 0;
                dbus_message_iter_get_fixed_array(&sub, &bytes, &len);
                if (bytes && len >= 2) {
                    uint16_t raw = ((uint16_t)bytes[0] << 8) | (uint16_t)bytes[1];
                    if (raw <= 350) {
                        st->dbus_speed_kmh = (float)raw;
                        st->dbus_speed_ms  = t_ms;
                    }
                }
            }
        }
        dbus_message_unref(msg);
    }
}
#endif

/* ---------------------- SocketCAN Passive Listener ---------------------- */

static int open_can_socket(const char *ifname) {
#ifdef __linux__
    int fd = socket(PF_CAN, SOCK_RAW | SOCK_NONBLOCK | SOCK_CLOEXEC, CAN_RAW);
    if (fd < 0) {
        return -1;
    }
    struct ifreq ifr;
    memset(&ifr, 0, sizeof(ifr));
    snprintf(ifr.ifr_name, sizeof(ifr.ifr_name), "%s", ifname);
    if (ioctl(fd, SIOCGIFINDEX, &ifr) < 0) {
        close(fd);
        return -1;
    }

    /* Filter strictly to speed (0x1AB) and ambient feedback (0x455, 0x3FD) */
    struct can_filter filters[3] = {
        { .can_id = 0x1AB, .can_mask = CAN_SFF_MASK },
        { .can_id = 0x455, .can_mask = CAN_SFF_MASK },
        { .can_id = 0x3FD, .can_mask = CAN_SFF_MASK }
    };
    (void)setsockopt(fd, SOL_CAN_RAW, CAN_RAW_FILTER, filters, sizeof(filters));

    struct sockaddr_can addr;
    memset(&addr, 0, sizeof(addr));
    addr.can_family  = AF_CAN;
    addr.can_ifindex = ifr.ifr_ifindex;
    if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) < 0) {
        close(fd);
        return -1;
    }
    return fd;
#else
    (void)ifname;
    return -1;
#endif
}

static void poll_can_frames(int can_fd, app_state_t *st, uint64_t t_ms) {
#ifdef __linux__
    if (can_fd < 0) return;
    struct can_frame cf;
    while (read(can_fd, &cf, sizeof(cf)) == (ssize_t)sizeof(cf)) {
        uint32_t id = cf.can_id & CAN_SFF_MASK;
        if (id == 0x1AB && cf.can_dlc >= 8) {
            /* CLU_DisSpdVal: byte 6..7 low 10 bits LE, 0.5 km/h per LSB */
            uint16_t raw = (uint16_t)(((cf.data[7] & 0x03u) << 8) | cf.data[6]);
            if (raw < 0x3FE) {
                st->can_speed_kmh = (float)raw * 0.5f;
                st->can_speed_ms  = t_ms;
            }
        } else if (id == 0x455 && cf.can_dlc >= 6) {
            /* BCM upper ambient RGB + brightness feedback */
            st->bcm_seen      = 1;
            st->bcm_bright    = (cf.data[0] & 0x1Fu);
            if (st->bcm_bright > 0) st->bcm_bright -= 1; /* protocol encodes level+1 */
            st->bcm_upper_rgb[0] = cf.data[3];
            st->bcm_upper_rgb[1] = cf.data[4];
            st->bcm_upper_rgb[2] = cf.data[5];
        } else if (id == 0x3FD && cf.can_dlc >= 7) {
            st->bcm_seen      = 1;
            st->bcm_dual_mode = ((cf.data[0] >> 2) & 0x03u) == 2 ? 1 : 0;
            st->bcm_lower_rgb[0] = cf.data[4];
            st->bcm_lower_rgb[1] = cf.data[5];
            st->bcm_lower_rgb[2] = cf.data[6];
        }
    }
#else
    (void)can_fd; (void)st; (void)t_ms;
#endif
}

/* ---------------------- Lighting Controller & Wear Guard ---------------------- */

static void update_speed_source(app_state_t *st, uint64_t t_ms) {
    if (st->sim_speed_active) {
        st->speed_kmh    = st->sim_speed_kmh;
        st->speed_source = "sim";
    } else if (st->dbus_speed_ms > 0 && (t_ms - st->dbus_speed_ms) < 5000) {
        st->speed_kmh    = st->dbus_speed_kmh;
        st->speed_source = "dbus";
    } else if (st->can_speed_ms > 0 && (t_ms - st->can_speed_ms) < 5000) {
        st->speed_kmh    = st->can_speed_kmh;
        st->speed_source = "can0";
    } else if (st->dbus_speed_ms > 0) {
        st->speed_kmh    = st->dbus_speed_kmh;
        st->speed_source = "dbus_stale";
    } else {
        st->speed_source = "none";
    }
}

static void evaluate_lighting(app_state_t *st, uint64_t t_ms) {
    update_speed_source(st, t_ms);

    if (st->mode == MODE_OFF) {
        return;
    }

    /* Respect user interacting with OEM Ambient Light settings screen */
    if (t_ms < st->user_busy_until_ms) {
        return;
    }

    /* Enforce rolling hourly BCM EEPROM wear budget */
    int tx_hour = hourly_tx_count(st, t_ms);
    if (tx_hour >= st->max_tx_per_hour) {
        st->tx_rate_limited++;
        return;
    }

    int eff_cm = (st->mode == MODE_DUAL) ? 1 : st->color_mode;
    int target_upper  = st->last_sent_upper >= 0 ? st->last_sent_upper : map_hmc_idx(8, eff_cm);
    int target_lower  = st->last_sent_lower >= 0 ? st->last_sent_lower : map_hmc_idx(15, eff_cm);
    int target_bright = st->orig_captured ? st->orig_bright : 6;

    if (st->mode == MODE_SPEED) {
        target_upper = speed_to_color_idx(st->speed_kmh, eff_cm);
        target_lower = target_upper;
        if (st->bright_sync) {
            target_bright = speed_to_brightness(st->speed_kmh, st->min_bright, st->max_bright);
        }
    } else if (st->mode == MODE_MUSIC) {
        if (st->audio_active) {
            int c = music_to_color_idx(st->energy_ema, st->bass_ema, st->mid_ema,
                                       st->high_ema, st->beat_flag, eff_cm);
            target_upper = c;
            target_lower = c;
            if (st->bright_sync) {
                int base = st->orig_captured ? st->orig_bright : 6;
                int b = base - 2 + (int)(st->energy_ema * 5.0f + 0.5f);
                if (b < st->min_bright) b = st->min_bright;
                if (b > st->max_bright) b = st->max_bright;
                target_bright = b;
            }
        } else {
            /* Graceful fallback when silent or on FM/DAB radio bypass */
            target_upper = speed_to_color_idx(st->speed_kmh, eff_cm);
            target_lower = target_upper;
        }
    } else if (st->mode == MODE_DUAL) {
        /* Signature IONIQ 6 Dual-Zone: Upper = Speed, Lower = Music (or speed accent) */
        target_upper = speed_to_color_idx(st->speed_kmh, eff_cm);
        if (st->audio_active) {
            target_lower = music_to_color_idx(st->energy_ema, st->bass_ema, st->mid_ema,
                                              st->high_ema, st->beat_flag, eff_cm);
        } else {
            target_lower = speed_to_accent_idx(st->speed_kmh, eff_cm);
        }
        if (st->bright_sync) {
            if (st->audio_active) {
                int base = st->orig_captured ? st->orig_bright : 6;
                int b = base - 1 + (int)(st->energy_ema * 4.0f + 0.5f);
                if (b < st->min_bright) b = st->min_bright;
                if (b > st->max_bright) b = st->max_bright;
                target_bright = b;
            } else {
                target_bright = speed_to_brightness(st->speed_kmh, st->min_bright, st->max_bright);
            }
        }
    }

    int changed = 0;

    /* Check upper zone change with hysteresis & per-zone cooldown */
    if (target_upper != st->last_sent_upper) {
        int speed_driven = (st->mode == MODE_SPEED || st->mode == MODE_DUAL);
        int pass_hyst = (st->last_sent_upper < 0) ||
                        (lut_distance_sq(target_upper, st->last_sent_upper, eff_cm) >= st->rgb_dist_sq_thresh);
        if (speed_driven && st->last_sent_upper >= 0) {
            if (fabsf(st->speed_kmh - st->last_sent_speed) < st->speed_hysteresis_kmh) {
                pass_hyst = 0;
            }
        }
        if (pass_hyst) {
            if (st->last_upper_tx_ms == 0 || (t_ms - st->last_upper_tx_ms) >= st->min_interval_ms) {
                st->cmd_upper        = target_upper;
                st->last_sent_upper  = target_upper;
                st->last_sent_speed  = st->speed_kmh;
                st->last_upper_tx_ms = t_ms;
                st->tx_count_upper++;
                record_hourly_tx(st, t_ms);
                changed = 1;
            } else {
                st->tx_rate_limited++;
            }
        }
    }

    /* Check lower zone change with hysteresis & per-zone cooldown */
    if (target_lower != st->last_sent_lower) {
        int pass_hyst = (st->last_sent_lower < 0) ||
                        (lut_distance_sq(target_lower, st->last_sent_lower, eff_cm) >= st->rgb_dist_sq_thresh);
        if (pass_hyst) {
            if (st->last_lower_tx_ms == 0 || (t_ms - st->last_lower_tx_ms) >= st->min_interval_ms) {
                st->cmd_lower        = target_lower;
                st->last_sent_lower  = target_lower;
                st->last_lower_tx_ms = t_ms;
                st->tx_count_lower++;
                record_hourly_tx(st, t_ms);
                changed = 1;
            } else {
                st->tx_rate_limited++;
            }
        }
    }

    /* Check brightness change if bright_sync enabled */
    if (st->bright_sync && target_bright != st->last_sent_bright) {
        if (st->last_bright_tx_ms == 0 || (t_ms - st->last_bright_tx_ms) >= st->min_interval_ms) {
            st->cmd_bright        = target_bright;
            st->cmd_apply_bright  = 1;
            st->last_sent_bright  = target_bright;
            st->last_bright_tx_ms = t_ms;
            st->tx_count_bright++;
            record_hourly_tx(st, t_ms);
            changed = 1;
        } else {
            st->tx_rate_limited++;
        }
    }

    if (changed) {
        st->cmd_active  = 1;
        st->cmd_restore = 0;
        st->cmd_seq++;
    }
}

static void trigger_mode_change(app_state_t *st, sync_mode_t new_mode) {
    sync_mode_t old_mode = st->mode;
    st->mode = new_mode;

    if (new_mode == MODE_OFF) {
        st->cmd_active = 0;
        if (old_mode != MODE_OFF && st->orig_captured) {
            st->cmd_upper        = st->orig_upper;
            st->cmd_lower        = st->orig_lower;
            st->cmd_bright       = st->orig_bright;
            st->cmd_apply_bright = 1;
            st->cmd_restore      = 1;
            st->cmd_seq++;
        }
        st->last_sent_upper  = -1;
        st->last_sent_lower  = -1;
        st->last_sent_bright = -1;
    } else {
        /* Force immediate evaluation on mode activation */
        st->last_sent_upper   = -1;
        st->last_sent_lower   = -1;
        st->last_sent_bright  = -1;
        st->last_upper_tx_ms  = 0;
        st->last_lower_tx_ms  = 0;
        st->last_bright_tx_ms = 0;
        st->cmd_restore       = 0;
        st->cmd_apply_bright  = st->bright_sync ? 1 : 0;
    }
}

/* ---------------------- Minimal Localhost HTTP Server ---------------------- */

static int query_get_str(const char *query, const char *key, char *out, size_t out_sz) {
    if (!query || !key || !out || out_sz == 0) return 0;
    size_t klen = strlen(key);
    const char *p = query;
    while (*p) {
        if (strncmp(p, key, klen) == 0 && p[klen] == '=') {
            p += klen + 1;
            size_t i = 0;
            while (*p && *p != '&' && *p != ' ' && i + 1 < out_sz) {
                out[i++] = *p++;
            }
            out[i] = '\0';
            return 1;
        }
        const char *amp = strchr(p, '&');
        if (!amp) break;
        p = amp + 1;
    }
    return 0;
}

static int query_get_int(const char *query, const char *key, int *out) {
    char buf[32];
    if (!query_get_str(query, key, buf, sizeof(buf))) return 0;
    *out = atoi(buf);
    return 1;
}

static void send_http(int fd, int code, const char *ctype, const char *body, size_t len) {
    char hdr[512];
    int hlen = snprintf(hdr, sizeof(hdr),
        "HTTP/1.1 %d %s\r\n"
        "Content-Type: %s\r\n"
        "Content-Length: %zu\r\n"
        "Access-Control-Allow-Origin: *\r\n"
        "Cache-Control: no-store\r\n"
        "Connection: close\r\n\r\n",
        code, code == 200 ? "OK" : "Bad Request", ctype, len);
    if (hlen > 0) {
        (void)write(fd, hdr, (size_t)hlen);
    }
    if (body && len > 0) {
        (void)write(fd, body, len);
    }
}

static const char INDEX_HTML[] =
"<!doctype html><html><head><meta charset=utf-8><meta name=viewport content='width=device-width,initial-scale=1'>"
"<title>luce — IONIQ 6 Ambient Sync</title><style>"
"body{font-family:system-ui,sans-serif;background:#0b101b;color:#e7eefc;margin:0;padding:18px;max-width:720px}"
"h1{font-size:20px;margin:0 0 12px}.row{display:flex;gap:10px;flex-wrap:wrap;margin:10px 0}"
"button{background:#1b263b;color:#e7eefc;border:1px solid #33486b;border-radius:10px;padding:10px 16px;font-size:15px;cursor:pointer}"
"button.on{background:#1888f8;border-color:#5bb4ff;font-weight:700}"
".card{background:#131b2c;border:1px solid #24334d;border-radius:14px;padding:14px;margin:12px 0}"
".bar{height:24px;border-radius:12px;margin:6px 0;transition:background .3s}.m{height:10px;background:#1e2c44;border-radius:6px;overflow:hidden}"
".m>div{height:100%;background:#18d8fc;transition:width .1s}pre{font-size:12px;color:#9bb0d3;overflow:auto}"
".warn{color:#ffb347;font-size:13px}"
"</style></head><body><h1>luce · IONIQ 6</h1>"
"<div class=card><div><b>Mode</b></div><div class=row>"
"<button id=m_dual onclick=\"setM('dual')\">Dual (Speed + Music)</button>"
"<button id=m_speed onclick=\"setM('speed')\">Speed</button>"
"<button id=m_music onclick=\"setM('music')\">Music</button>"
"<button id=m_off onclick=\"setM('off')\">Off (Restore)</button></div>"
"<div><b>EEPROM Wear Profile</b></div><div class=row>"
"<button id=p_safe onclick=\"setP('safe')\">Safe (2.0s)</button>"
"<button id=p_balanced onclick=\"setP('balanced')\">Balanced (1.0s)</button>"
"<button id=p_pulse onclick=\"setP('pulse')\">Pulse (0.4s)</button></div></div>"
"<div class=card><div>Upper Strip (<span id=u_lbl>-</span>)</div><div id=u_bar class=bar></div>"
"<div>Lower Strip (<span id=l_lbl>-</span>)</div><div id=l_bar class=bar></div>"
"<div>Speed: <b id=spd>0</b> km/h (<span id=src>-</span>) | Audio: <b id=aud>idle</b> | BCM TX/hr: <b id=txh>0</b></div>"
"<div class=warn id=warn></div>"
"<div style='margin-top:8px'>Bass</div><div class=m><div id=mb></div></div>"
"<div style='margin-top:6px'>Energy</div><div class=m><div id=me></div></div></div>"
"<pre id=raw></pre><script>"
"function setM(m){fetch('/mode?set='+m).then(poll)}"
"function setP(p){fetch('/mode?profile='+p).then(poll)}"
"function poll(){fetch('/status').then(r=>r.json()).then(d=>{"
"['dual','speed','music','off'].forEach(x=>document.getElementById('m_'+x).className=d.mode===x?'on':'');"
"['safe','balanced','pulse'].forEach(x=>document.getElementById('p_'+x).className=d.profile===x?'on':'');"
"document.getElementById('u_bar').style.background=d.upper_hex;"
"document.getElementById('l_bar').style.background=d.lower_hex;"
"document.getElementById('u_lbl').textContent='#'+d.upper_idx+' '+d.upper_hex;"
"document.getElementById('l_lbl').textContent='#'+d.lower_idx+' '+d.lower_hex;"
"document.getElementById('spd').textContent=d.speed_kmh.toFixed(1);"
"document.getElementById('src').textContent=d.speed_source;"
"document.getElementById('aud').textContent=d.audio_active?'LIVE':'silent';"
"document.getElementById('txh').textContent=d.tx_last_hour+'/'+d.max_tx_per_hour;"
"document.getElementById('mb').style.width=Math.round(d.audio_bass*100)+'%';"
"document.getElementById('me').style.width=Math.round(d.audio_energy*100)+'%';"
"let w='';if(d.drive_link)w+='Link to drive mode is ON in OEM settings (may override custom color). ';"
"if(!d.eeprom_safe)w+='Pulse profile increases BCM EEPROM write frequency.';"
"document.getElementById('warn').textContent=w;"
"document.getElementById('raw').textContent=JSON.stringify(d,null,2);});}"
"setInterval(poll,400);poll();</script></body></html>";

static void handle_http_client(int cfd, app_state_t *st, uint64_t t_ms) {
    char req[2048];
    ssize_t n = read(cfd, req, sizeof(req) - 1);
    if (n <= 0) {
        close(cfd);
        return;
    }
    req[n] = '\0';

    char method[16] = {0}, target[512] = {0};
    if (sscanf(req, "%15s %511s", method, target) != 2) {
        send_http(cfd, 400, "text/plain", "bad request\n", 12);
        close(cfd);
        return;
    }

    char *query = strchr(target, '?');
    if (query) {
        *query++ = '\0';
    }

    char body[2048];

    if (strcmp(target, "/cmd") == 0) {
        /* Polled every 250ms by AppSetup QML bridge */
        st->bridge_seen    = 1;
        st->bridge_last_ms = t_ms;
        int len = snprintf(body, sizeof(body),
            "{\"seq\":%llu,\"active\":%d,\"zone\":\"%s\",\"upper\":%d,\"lower\":%d,"
            "\"brightness\":%d,\"apply_bright\":%d,\"restore\":%d}\n",
            (unsigned long long)st->cmd_seq,
            st->cmd_active,
            (st->mode == MODE_DUAL) ? "dual" : "single",
            st->cmd_upper,
            st->cmd_lower,
            st->cmd_bright,
            st->cmd_apply_bright,
            st->cmd_restore);
        send_http(cfd, 200, "application/json", body, (size_t)len);
    } else if (strcmp(target, "/report") == 0) {
        st->bridge_seen    = 1;
        st->bridge_last_ms = t_ms;
        int u = 0, l = 0, s = 0, b = 6, dl = 0, busy = 0, cm = 1;
        int has_u = query_get_int(query, "upper", &u);
        int has_l = query_get_int(query, "lower", &l);
        int has_s = query_get_int(query, "single", &s);
        int has_b = query_get_int(query, "bright", &b);
        if (query_get_int(query, "color_mode", &cm) && cm == 1) {
            st->color_mode = 1;
        }
        if (query_get_int(query, "drive_link", &dl)) {
            st->drive_link = dl ? 1 : 0;
        }
        if (query_get_int(query, "busy", &busy) && busy) {
            st->user_busy_until_ms = t_ms + USER_BUSY_HOLD_MS;
        }
        if ((!st->orig_captured || (st->mode == MODE_OFF && has_b && b > 0)) && (has_u || has_s)) {
            if (has_b && b > 0) {
                st->orig_upper    = (has_u && u >= 0 && u < 64) ? u : ((has_s && s >= 0 && s < 64) ? s : 8);
                st->orig_lower    = (has_l && l >= 0 && l < 64) ? l : st->orig_upper;
                st->orig_single   = (has_s && s >= 0 && s < 64) ? s : st->orig_upper;
                st->orig_bright   = (b >= 1 && b <= 10) ? b : 6;
                st->orig_captured = 1;
            }
        }
        send_http(cfd, 200, "application/json", "{\"ok\":true}\n", 12);
    } else if (strcmp(target, "/mode") == 0) {
        char val[32];
        if (query_get_str(query, "profile", val, sizeof(val))) {
            if (strcmp(val, "safe") == 0) apply_profile(st, PROFILE_SAFE);
            else if (strcmp(val, "balanced") == 0) apply_profile(st, PROFILE_BALANCED);
            else if (strcmp(val, "pulse") == 0) apply_profile(st, PROFILE_PULSE);
        }
        int ival = 0;
        if (query_get_int(query, "min_ms", &ival) && ival >= 250 && ival <= 30000) {
            st->min_interval_ms = (uint64_t)ival;
        }
        if (query_get_int(query, "bright_sync", &ival)) {
            st->bright_sync = ival ? 1 : 0;
            st->cmd_apply_bright = st->bright_sync;
        }
        if (query_get_int(query, "min_bright", &ival) && ival >= 1 && ival <= 10) {
            st->min_bright = ival;
        }
        if (query_get_int(query, "max_bright", &ival) && ival >= 1 && ival <= 10) {
            st->max_bright = ival;
        }
        if (query_get_str(query, "set", val, sizeof(val))) {
            if (strcmp(val, "off") == 0) trigger_mode_change(st, MODE_OFF);
            else if (strcmp(val, "speed") == 0) trigger_mode_change(st, MODE_SPEED);
            else if (strcmp(val, "music") == 0) trigger_mode_change(st, MODE_MUSIC);
            else if (strcmp(val, "dual") == 0) trigger_mode_change(st, MODE_DUAL);
        }
        evaluate_lighting(st, t_ms);
        int len = snprintf(body, sizeof(body),
            "{\"ok\":true,\"mode\":\"%s\",\"profile\":\"%s\",\"min_interval_ms\":%llu,\"seq\":%llu}\n",
            mode_name(st->mode), profile_name(st->profile),
            (unsigned long long)st->min_interval_ms,
            (unsigned long long)st->cmd_seq);
        send_http(cfd, 200, "application/json", body, (size_t)len);
    } else if (strcmp(target, "/sim") == 0) {
        int clear = 0;
        char sbuf[32];
        if (query_get_int(query, "clear", &clear) && clear) {
            st->sim_speed_active = 0;
        } else if (query_get_str(query, "speed", sbuf, sizeof(sbuf))) {
            st->sim_speed_kmh    = (float)atof(sbuf);
            st->sim_speed_active = 1;
        }
        evaluate_lighting(st, t_ms);
        int len = snprintf(body, sizeof(body),
            "{\"ok\":true,\"sim_speed_active\":%d,\"speed_kmh\":%.1f,\"upper\":%d,\"lower\":%d,\"seq\":%llu}\n",
            st->sim_speed_active, st->speed_kmh, st->cmd_upper, st->cmd_lower,
            (unsigned long long)st->cmd_seq);
        send_http(cfd, 200, "application/json", body, (size_t)len);
    } else if (strcmp(target, "/status") == 0) {
        const rgb8_t *lut = active_lut((st->mode == MODE_DUAL) ? 1 : st->color_mode);
        int ui = (st->cmd_upper >= 0 && st->cmd_upper < 64) ? st->cmd_upper : 8;
        int li = (st->cmd_lower >= 0 && st->cmd_lower < 64) ? st->cmd_lower : 15;
        char uhex[10], lhex[10];
        snprintf(uhex, sizeof(uhex), "#%02x%02x%02x", lut[ui].r, lut[ui].g, lut[ui].b);
        snprintf(lhex, sizeof(lhex), "#%02x%02x%02x", lut[li].r, lut[li].g, lut[li].b);
        int bridge_ok = st->bridge_seen && (t_ms - st->bridge_last_ms) < 3000;
        int len = snprintf(body, sizeof(body),
            "{\n"
            "  \"mode\": \"%s\",\n"
            "  \"profile\": \"%s\",\n"
            "  \"color_mode\": %d,\n"
            "  \"eeprom_safe\": %s,\n"
            "  \"min_interval_ms\": %llu,\n"
            "  \"bright_sync\": %s,\n"
            "  \"speed_kmh\": %.1f,\n"
            "  \"speed_source\": \"%s\",\n"
            "  \"audio_active\": %s,\n"
            "  \"audio_frames_total\": %llu,\n"
            "  \"audio_energy\": %.3f,\n"
            "  \"audio_bass\": %.3f,\n"
            "  \"audio_mid\": %.3f,\n"
            "  \"audio_high\": %.3f,\n"
            "  \"beat\": %s,\n"
            "  \"upper_idx\": %d,\n"
            "  \"upper_hex\": \"%s\",\n"
            "  \"lower_idx\": %d,\n"
            "  \"lower_hex\": \"%s\",\n"
            "  \"brightness\": %d,\n"
            "  \"cmd_seq\": %llu,\n"
            "  \"bridge_connected\": %s,\n"
            "  \"orig_captured\": %s,\n"
            "  \"orig_upper\": %d,\n"
            "  \"orig_lower\": %d,\n"
            "  \"orig_bright\": %d,\n"
            "  \"drive_link\": %s,\n"
            "  \"bcm_seen\": %s,\n"
            "  \"bcm_bright\": %d,\n"
            "  \"tx_count_upper\": %llu,\n"
            "  \"tx_count_lower\": %llu,\n"
            "  \"tx_count_bright\": %llu,\n"
            "  \"tx_last_hour\": %d,\n"
            "  \"max_tx_per_hour\": %d,\n"
            "  \"tx_rate_limited\": %llu\n"
            "}\n",
            mode_name(st->mode),
            profile_name(st->profile),
            st->color_mode,
            (st->min_interval_ms >= 1000) ? "true" : "false",
            (unsigned long long)st->min_interval_ms,
            st->bright_sync ? "true" : "false",
            st->speed_kmh,
            st->speed_source ? st->speed_source : "none",
            st->audio_active ? "true" : "false",
            (unsigned long long)st->audio_frames_total,
            st->energy_ema,
            st->bass_ema,
            st->mid_ema,
            st->high_ema,
            st->beat_flag ? "true" : "false",
            ui, uhex,
            li, lhex,
            st->cmd_bright,
            (unsigned long long)st->cmd_seq,
            bridge_ok ? "true" : "false",
            st->orig_captured ? "true" : "false",
            st->orig_upper, st->orig_lower, st->orig_bright,
            st->drive_link ? "true" : "false",
            st->bcm_seen ? "true" : "false",
            st->bcm_bright,
            (unsigned long long)st->tx_count_upper,
            (unsigned long long)st->tx_count_lower,
            (unsigned long long)st->tx_count_bright,
            hourly_tx_count(st, t_ms),
            st->max_tx_per_hour,
            (unsigned long long)st->tx_rate_limited);
        send_http(cfd, 200, "application/json", body, (size_t)len);
    } else if (strcmp(target, "/") == 0) {
        send_http(cfd, 200, "text/html; charset=utf-8", INDEX_HTML, sizeof(INDEX_HTML) - 1);
    } else {
        send_http(cfd, 404, "text/plain", "not found\n", 10);
    }

    close(cfd);
}

static int open_http_server(const char *bind_ip, int port) {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) return -1;

    int one = 1;
    (void)setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    int flags = fcntl(fd, F_GETFL, 0);
    if (flags >= 0) {
        (void)fcntl(fd, F_SETFL, flags | O_NONBLOCK);
    }

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port   = htons((uint16_t)port);
    if (inet_pton(AF_INET, bind_ip, &addr.sin_addr) != 1) {
        addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    }

    if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) < 0) {
        close(fd);
        return -1;
    }
    if (listen(fd, 16) < 0) {
        close(fd);
        return -1;
    }
    return fd;
}

static void usage(const char *argv0) {
    fprintf(stderr,
        "Usage: %s [options]\n"
        "  --mode <off|speed|music|dual>      Initial mode (default: dual)\n"
        "  --profile <safe|balanced|pulse>    BCM EEPROM wear profile (default: safe)\n"
        "  --bright-sync <0|1>                Modulate brightness too (default: 0)\n"
        "  --color-mode <0|1>                 Wheel LUT: 1=IONIQ 6 New HMC (default), 0=Legacy\n"
        "  --port <port>                      HTTP control/bridge port (default: 8790)\n"
        "  --bind <ip>                        HTTP bind address (default: 127.0.0.1)\n"
        "  --can <ifname>                     SocketCAN iface (default: can0)\n"
        "  --shm <path>                       PCM tap SHM path (default: %s)\n",
        argv0, AMBIENT_SHM_PATH);
}

int main(int argc, char **argv) {
    app_state_t st;
    memset(&st, 0, sizeof(st));
    st.mode             = MODE_DUAL;
    st.color_mode       = 1; /* IONIQ 6 New HMC LUT_9f3ca0 */
    st.bright_sync      = 0;
    st.min_bright       = 3;
    st.max_bright       = 10;
    st.speed_source     = "none";
    st.cmd_upper        = 8;
    st.cmd_lower        = 15;
    st.cmd_bright       = 6;
    st.last_sent_upper  = -1;
    st.last_sent_lower  = -1;
    st.last_sent_bright = -1;
    st.agc_peak         = 0.10f;
    apply_profile(&st, PROFILE_SAFE);

    int port = DEFAULT_PORT;
    const char *bind_ip  = "127.0.0.1";
    const char *can_if   = "can0";
    const char *shm_path = AMBIENT_SHM_PATH;

    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--mode") == 0 && i + 1 < argc) {
            const char *m = argv[++i];
            if (strcmp(m, "off") == 0) st.mode = MODE_OFF;
            else if (strcmp(m, "speed") == 0) st.mode = MODE_SPEED;
            else if (strcmp(m, "music") == 0) st.mode = MODE_MUSIC;
            else if (strcmp(m, "dual") == 0) st.mode = MODE_DUAL;
        } else if (strcmp(argv[i], "--profile") == 0 && i + 1 < argc) {
            const char *p = argv[++i];
            if (strcmp(p, "safe") == 0) apply_profile(&st, PROFILE_SAFE);
            else if (strcmp(p, "balanced") == 0) apply_profile(&st, PROFILE_BALANCED);
            else if (strcmp(p, "pulse") == 0) apply_profile(&st, PROFILE_PULSE);
        } else if (strcmp(argv[i], "--bright-sync") == 0 && i + 1 < argc) {
            st.bright_sync = atoi(argv[++i]) ? 1 : 0;
        } else if (strcmp(argv[i], "--color-mode") == 0 && i + 1 < argc) {
            st.color_mode = atoi(argv[++i]) ? 1 : 0;
        } else if (strcmp(argv[i], "--port") == 0 && i + 1 < argc) {
            port = atoi(argv[++i]);
        } else if (strcmp(argv[i], "--bind") == 0 && i + 1 < argc) {
            bind_ip = argv[++i];
        } else if (strcmp(argv[i], "--can") == 0 && i + 1 < argc) {
            can_if = argv[++i];
        } else if (strcmp(argv[i], "--shm") == 0 && i + 1 < argc) {
            shm_path = argv[++i];
        } else if (strcmp(argv[i], "-h") == 0 || strcmp(argv[i], "--help") == 0) {
            usage(argv[0]);
            return 0;
        }
    }

    signal(SIGINT, on_signal);
    signal(SIGTERM, on_signal);
    signal(SIGPIPE, SIG_IGN);

    int http_fd = open_http_server(bind_ip, port);
    if (http_fd < 0) {
        fprintf(stderr, "luced: failed to bind %s:%d: %s\n", bind_ip, port, strerror(errno));
        return 1;
    }

    st.shm = open_audio_shm(shm_path);
    int can_fd = open_can_socket(can_if);

#ifndef NO_DBUS
    DBusConnection *dbus_conn = dbus_try_connect();
#endif

    fprintf(stderr,
        "luced: started on %s:%d mode=%s profile=%s (%llums) shm=%s can=%s dbus=%s\n",
        bind_ip, port, mode_name(st.mode), profile_name(st.profile),
        (unsigned long long)st.min_interval_ms,
        st.shm ? "ok" : "none",
        can_fd >= 0 ? can_if : "none",
#ifndef NO_DBUS
        dbus_conn ? "ok" : "pending"
#else
        "disabled"
#endif
    );
    fflush(stderr);

    while (!g_stop) {
        struct pollfd pfds[2];
        int nfds = 0;
        pfds[nfds].fd     = http_fd;
        pfds[nfds].events = POLLIN;
        nfds++;
        int can_pfd_idx = -1;
        if (can_fd >= 0) {
            can_pfd_idx = nfds;
            pfds[nfds].fd     = can_fd;
            pfds[nfds].events = POLLIN;
            nfds++;
        }

        int rc = poll(pfds, (nfds_t)nfds, TICK_MS);
        uint64_t t_ms = now_ms();

        if (rc > 0) {
            if (pfds[0].revents & POLLIN) {
                for (;;) {
                    int cfd = accept(http_fd, NULL, NULL);
                    if (cfd < 0) break;
                    handle_http_client(cfd, &st, t_ms);
                }
            }
            if (can_pfd_idx >= 0 && (pfds[can_pfd_idx].revents & POLLIN)) {
                poll_can_frames(can_fd, &st, t_ms);
            }
        }

#ifndef NO_DBUS
        poll_dbus_speed(&dbus_conn, &st, t_ms);
#endif
        process_audio_dsp(&st, t_ms);
        evaluate_lighting(&st, t_ms);
    }

    close(http_fd);
    if (can_fd >= 0) close(can_fd);
#ifndef NO_DBUS
    if (dbus_conn) dbus_connection_unref(dbus_conn);
#endif
    if (st.shm) munmap(st.shm, sizeof(ambient_shm_t));
    fprintf(stderr, "luced: clean exit\n");
    return 0;
}
