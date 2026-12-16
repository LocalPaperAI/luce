#ifndef AMBIENT_PALETTE_H
#define AMBIENT_PALETTE_H

#include <stdint.h>

typedef struct {
    uint8_t r;
    uint8_t g;
    uint8_t b;
} rgb8_t;

/*
 * Exact 64-entry IONIQ 6 "New HMC" custom ambient light wheel (color_mode == 1),
 * extracted directly from AppSetup .rodata (LUT_9f3ca0 / LUT_9f42a0) and verified
 * bit-for-bit against live CAN 0x4AD / 0x05F TX frames on the Gen5W_L VM.
 *
 *   0.. 5: Pale Mint -> Aqua Mint
 *   6.. 8: Electric Cyan -> Ice Blue
 *   9..15: Sky Blue -> Deep Electric Cobalt
 *  16..24: Deep Indigo -> Royal Purple
 *  25..32: Vivid Violet -> Neon Magenta
 *  33..42: Hot Pink -> Ruby Crimson
 *  43..48: Track Red -> Fiery Red-Orange
 *  49..63: Coral -> Warm Sunset Amber -> Champagne Gold
 */
static const rgb8_t LUT_NEW_HMC_64[64] = {
    {247, 255, 182}, {230, 254, 186}, {210, 255, 188}, {175, 254, 191},
    {119, 254, 196}, { 58, 255, 198}, { 10, 255, 235}, {  0, 217, 245},
    {  0, 180, 255}, {  0, 161, 255}, {  0, 140, 255}, {  0, 125, 255},
    {  0, 115, 254}, {  0,  99, 255}, {  0,  85, 255}, {  0,  62, 255},
    { 25,   0, 255}, { 55,   0, 255}, { 81,   0, 255}, {100,   0, 255},
    {109,  42, 255}, {122,  52, 255}, {125,  25, 255}, {128,   0, 255},
    {130,   0, 255}, {143,   0, 255}, {156,   0, 255}, {167,   0, 255},
    {176,   0, 255}, {195,   0, 254}, {205,   0, 254}, {232,   0, 254},
    {255,   0, 241}, {255,   0, 195}, {255,   0, 158}, {255,   0, 137},
    {255,   0, 117}, {255,   0, 111}, {255,   0, 106}, {255,   0, 101},
    {254,   0,  95}, {255,   0,  72}, {254,   0,  58}, {254,   0,  30},
    {255,   3,  10}, {254,  34,   0}, {255,  48,  23}, {255,  60,  42},
    {255,  65,  49}, {255,  73,  73}, {255,  88,  88}, {255,  96, 106},
    {255, 107, 116}, {255, 113, 113}, {255, 125, 115}, {255, 137, 107},
    {255, 148, 119}, {255, 160, 111}, {255, 172, 113}, {255, 177, 108},
    {255, 191, 123}, {254, 207, 138}, {255, 216, 147}, {254, 237, 165}
};

/*
 * Legacy Gen5W_L 64-entry custom wheel (color_mode == 0 / KMC), extracted from
 * AppSetup .rodata (LUT_9f39a0 / LUT_9f3fa0), used automatically if a car reports mode 0.
 */
static const rgb8_t LUT_LEGACY_64[64] = {
    {255,  50,  29}, {255,  68,  35}, {255,  80,  39}, {255, 105,  48},
    {255, 120,  53}, {255, 143,  62}, {255, 166,  70}, {255, 195,  88},
    {255, 205, 118}, {255, 218, 158}, {255, 232, 200}, {255, 243, 230},
    {255, 255, 255}, {246, 255, 246}, {233, 255, 221}, {220, 255, 188},
    {202, 252, 147}, {166, 226,  91}, {168, 243,  98}, {149, 235,  98},
    {132, 229,  98}, {117, 223,  98}, {104, 221,  98}, { 93, 222, 105},
    { 81, 225, 118}, { 71, 231, 133}, { 62, 238, 152}, { 53, 245, 169},
    { 44, 250, 189}, { 37, 250, 207}, { 30, 250, 225}, { 25, 250, 237},
    { 20, 250, 249}, { 16, 244, 252}, { 16, 230, 252}, { 16, 210, 252},
    { 16, 187, 252}, { 16, 163, 252}, { 16, 138, 252}, { 16, 111, 252},
    { 16,  89, 248}, { 16,  67, 244}, { 16,  46, 242}, { 16,  32, 239},
    { 33,  28, 239}, { 47,  28, 239}, { 64,  28, 239}, { 82,  28, 239},
    {100,  28, 239}, {120,  28, 239}, {136,  29, 239}, {155,  33, 239},
    {169,  35, 239}, {183,  35, 234}, {193,  33, 224}, {204,  31, 210},
    {213,  27, 192}, {221,  23, 174}, {228,  19, 153}, {235,  14, 153},
    {239,  10, 116}, {246,   6,  96}, {250,   4,  81}, {254,   1,  69}
};

static inline const rgb8_t *active_lut(int color_mode) {
    return (color_mode == 0) ? LUT_LEGACY_64 : LUT_NEW_HMC_64;
}

static inline int nearest_lut_idx(rgb8_t target, const rgb8_t *lut) {
    int best = 0;
    int best_d = 99999999;
    for (int i = 0; i < 64; i++) {
        int dr = (int)lut[i].r - (int)target.r;
        int dg = (int)lut[i].g - (int)target.g;
        int db = (int)lut[i].b - (int)target.b;
        int d = dr * dr + dg * dg + db * db;
        if (d < best_d) {
            best_d = d;
            best = i;
        }
    }
    return best;
}

/* Convert a canonical New-HMC index into the active car's wheel index */
static inline int map_hmc_idx(int hmc_idx, int color_mode) {
    if (hmc_idx < 0) hmc_idx = 0;
    if (hmc_idx > 63) hmc_idx = 63;
    if (color_mode != 0) return hmc_idx;
    return nearest_lut_idx(LUT_NEW_HMC_64[hmc_idx], LUT_LEGACY_64);
}

/*
 * Strictly monotonic IONIQ 6 speed gradient (0 -> 155+ km/h) in New HMC indices.
 * Eliminates the old low-speed blue -> mint-green -> blue zigzag, and guarantees
 * every adjacent step has RGB squared distance > 1800 so no transition is ever blocked:
 *   Band 0 (  0.. 18): # 6 Electric Cyan     ( 10, 255, 235)
 *   Band 1 ( 18.. 35): # 8 Calm Ice Blue     (  0, 180, 255)
 *   Band 2 ( 35.. 52): #12 Ocean Blue        (  0, 115, 254)
 *   Band 3 ( 52.. 70): #15 Deep Cobalt       (  0,  62, 255)
 *   Band 4 ( 70.. 88): #19 Electric Indigo   (100,   0, 255)
 *   Band 5 ( 88..105): #25 Royal Violet      (143,   0, 255)
 *   Band 6 (105..122): #31 Neon Magenta      (232,   0, 254)
 *   Band 7 (122..138): #36 Hot Rose Crimson  (255,   0, 117)
 *   Band 8 (138..155): #41 Ruby Crimson      (255,   0,  72)
 *   Band 9 (155+    ): #44 Track Red         (255,   3,  10)
 */
#define SPEED_BAND_COUNT 10
static const float SPEED_BAND_THRESH_KMH[SPEED_BAND_COUNT - 1] = {
    18.0f, 35.0f, 52.0f, 70.0f, 88.0f, 105.0f, 122.0f, 138.0f, 155.0f
};
static const uint8_t SPEED_GRADIENT_HMC[SPEED_BAND_COUNT] = {
    6, 8, 12, 15, 19, 25, 31, 36, 41, 44
};
static const uint8_t SPEED_ACCENT_HMC[SPEED_BAND_COUNT] = {
    12, 15, 18, 23, 26, 30, 35, 40, 43, 46
};

/*
 * Schmitt-trigger speed band update: holds current_band unless speed crosses
 * boundary +/- half_deadband_kmh, completely eliminating boundary chatter.
 */
static inline int update_speed_band_schmitt(float speed_kmh, int current_band, float half_deadband_kmh) {
    if (speed_kmh < 0.0f) speed_kmh = 0.0f;
    if (half_deadband_kmh < 0.5f) half_deadband_kmh = 0.5f;

    if (current_band < 0 || current_band >= SPEED_BAND_COUNT) {
        int b = 0;
        while (b < SPEED_BAND_COUNT - 1 && speed_kmh >= SPEED_BAND_THRESH_KMH[b]) {
            b++;
        }
        return b;
    }

    int b = current_band;
    while (b < SPEED_BAND_COUNT - 1 && speed_kmh >= (SPEED_BAND_THRESH_KMH[b] + half_deadband_kmh)) {
        b++;
    }
    while (b > 0 && speed_kmh < (SPEED_BAND_THRESH_KMH[b - 1] - half_deadband_kmh)) {
        b--;
    }
    return b;
}

static inline int speed_band_to_color_idx(int band, int color_mode) {
    if (band < 0) band = 0;
    if (band >= SPEED_BAND_COUNT) band = SPEED_BAND_COUNT - 1;
    return map_hmc_idx((int)SPEED_GRADIENT_HMC[band], color_mode);
}

static inline int speed_band_to_accent_idx(int band, int color_mode) {
    if (band < 0) band = 0;
    if (band >= SPEED_BAND_COUNT) band = SPEED_BAND_COUNT - 1;
    return map_hmc_idx((int)SPEED_ACCENT_HMC[band], color_mode);
}

static inline int speed_to_color_idx(float speed_kmh, int color_mode) {
    int band = update_speed_band_schmitt(speed_kmh, -1, 1.0f);
    return speed_band_to_color_idx(band, color_mode);
}

static inline int speed_to_brightness(float speed_kmh, int min_b, int max_b) {
    if (min_b < 1) min_b = 1;
    if (max_b > 10) max_b = 10;
    if (min_b > max_b) min_b = max_b;
    float t = speed_kmh / 140.0f;
    if (t < 0.0f) t = 0.0f;
    if (t > 1.0f) t = 1.0f;
    int b = min_b + (int)(t * (float)(max_b - min_b) + 0.5f);
    if (b < min_b) b = min_b;
    if (b > max_b) b = max_b;
    return b;
}

/*
 * Musical mood + beat-accent mapping using smoothed spectral shares & beat phase.
 *   - Beat onset punch alternates contrasting vivid hues (`beat_parity` 0/1) so every
 *     beat-locked transition produces a crisp, unmistakable visual pulse!
 *   - Sustained phrase mood smoothly tracks spectral balance without noise-floor flips.
 */
static inline int music_to_color_idx(float energy, float bass_share, float high_share,
                                     int beat_onset, int beat_parity, int color_mode) {
    int hmc;

    if (beat_onset) {
        if (bass_share > 0.44f) {
            /* Heavy bass drop / kick: alternate Crimson Red <-> Neon Magenta / Hot Pink */
            if (energy > 0.68f) {
                hmc = (beat_parity & 1) ? 43 : 33;
            } else {
                hmc = (beat_parity & 1) ? 41 : 29;
            }
        } else if (high_share > 0.34f) {
            /* Bright synth / snare / electro hit: alternate Electric Cyan <-> Sunset Gold */
            hmc = (beat_parity & 1) ? 6 : 60;
        } else {
            /* Mid / pop / rock beat: alternate Vivid Violet <-> Electric Cobalt-Cyan */
            hmc = (beat_parity & 1) ? 31 : 7;
        }
        return map_hmc_idx(hmc, color_mode);
    }

    if (bass_share > 0.48f) {
        if (energy > 0.62f)      hmc = 36; /* Hot Rose Crimson */
        else if (energy > 0.34f) hmc = 31; /* Neon Magenta */
        else                     hmc = 25; /* Royal Violet */
    } else if (high_share > 0.36f) {
        if (energy > 0.62f)      hmc = 60; /* Warm Sunset Gold */
        else if (energy > 0.34f) hmc = 5;  /* Aqua Mint */
        else                     hmc = 6;  /* Electric Cyan */
    } else {
        if (energy > 0.64f)      hmc = 28; /* Vivid Violet */
        else if (energy > 0.40f) hmc = 18; /* Electric Indigo */
        else if (energy > 0.20f) hmc = 12; /* Ocean Blue */
        else                     hmc = 8;  /* Calm Ice Blue */
    }
    return map_hmc_idx(hmc, color_mode);
}

/*
 * Charging Progress Glow by HV Battery SoC % (0..100%):
 *   0..19%: Track Red        (43)
 *  20..39%: Warm Coral-Red   (47)
 *  40..54%: Warm Amber Gold  (60)
 *  55..74%: Electric Cyan    ( 7)
 *  75..87%: Aqua Mint        ( 5)
 *  88..100%: Vivid Green-Mint( 4)
 */
static inline int charge_soc_to_color_idx(float soc_pct, int color_mode) {
    int hmc;
    if (soc_pct < 20.0f)      hmc = 43;
    else if (soc_pct < 40.0f) hmc = 47;
    else if (soc_pct < 55.0f) hmc = 60;
    else if (soc_pct < 75.0f) hmc = 7;
    else if (soc_pct < 88.0f) hmc = 5;
    else                      hmc = 4;
    return map_hmc_idx(hmc, color_mode);
}

/*
 * Schmitt-trigger EV Drivetrain Power Bands (kW) with +/- 7 kW deadband so
 * steady cruising never flickers between colors:
 *   Band 0 (<= -60 kW): Heavy Regen     -> Upper #5 Aqua-Green,   Lower #6 Electric Cyan
 *   Band 1 (-59..-18 ): Moderate Regen  -> Upper #6 Electric Cyan, Lower #8 Ice Blue
 *   Band 2 (-17..+38 ): Cruise / Coast  -> Upper #8 Calm Ice Blue, Lower #15 Deep Cobalt
 *   Band 3 (+39..+95 ): Brisk Accel     -> Upper #18 Indigo,       Lower #15 Deep Cobalt
 *   Band 4 (+96..+155): Hard Accel      -> Upper #31 Neon Magenta, Lower #25 Royal Violet
 *   Band 5 (+156..205): Sport Pull      -> Upper #46 Red-Orange,   Lower #36 Crimson
 *   Band 6 (> +205 kW): Full Send       -> Upper #44 Track Red,    Lower #44 Track Red
 */
#define POWER_BAND_COUNT 7
static const float POWER_BAND_THRESH_KW[POWER_BAND_COUNT - 1] = {
    -60.0f, -18.0f, 38.0f, 95.0f, 155.0f, 205.0f
};
static const uint8_t POWER_UPPER_HMC[POWER_BAND_COUNT] = {
    5, 6, 8, 18, 31, 46, 44
};
static const uint8_t POWER_LOWER_HMC[POWER_BAND_COUNT] = {
    6, 8, 15, 15, 25, 36, 44
};

static inline int update_power_band_schmitt(float power_kw, int current_band, float half_deadband_kw) {
    if (half_deadband_kw < 2.0f) half_deadband_kw = 2.0f;
    if (current_band < 0 || current_band >= POWER_BAND_COUNT) {
        int b = 0;
        while (b < POWER_BAND_COUNT - 1 && power_kw >= POWER_BAND_THRESH_KW[b]) {
            b++;
        }
        return b;
    }
    int b = current_band;
    while (b < POWER_BAND_COUNT - 1 && power_kw >= (POWER_BAND_THRESH_KW[b] + half_deadband_kw)) {
        b++;
    }
    while (b > 0 && power_kw < (POWER_BAND_THRESH_KW[b - 1] - half_deadband_kw)) {
        b--;
    }
    return b;
}

static inline int power_band_to_upper_idx(int band, int color_mode) {
    if (band < 0) band = 0;
    if (band >= POWER_BAND_COUNT) band = POWER_BAND_COUNT - 1;
    return map_hmc_idx((int)POWER_UPPER_HMC[band], color_mode);
}

static inline int power_band_to_lower_idx(int band, int color_mode) {
    if (band < 0) band = 0;
    if (band >= POWER_BAND_COUNT) band = POWER_BAND_COUNT - 1;
    return map_hmc_idx((int)POWER_LOWER_HMC[band], color_mode);
}

static inline int lut_distance_sq(int idx_a, int idx_b, int color_mode) {
    if (idx_a < 0 || idx_a > 63 || idx_b < 0 || idx_b > 63) return 999999;
    const rgb8_t *lut = active_lut(color_mode);
    int dr = (int)lut[idx_a].r - (int)lut[idx_b].r;
    int dg = (int)lut[idx_a].g - (int)lut[idx_b].g;
    int db = (int)lut[idx_a].b - (int)lut[idx_b].b;
    return dr * dr + dg * dg + db * db;
}

#endif /* AMBIENT_PALETTE_H */
