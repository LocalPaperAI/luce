<div align="center">

# luce — Reactive Dual-Zone Ambient Lighting for Hyundai Gen5W_L

**Real-time speed, music, EV charging, regen & safety ambient lighting for rooted Hyundai IONIQ 6 Linux Gen5W_L head units**

[![Status](https://img.shields.io/badge/status-VM%20verified%20(v0.1)-f59e0b?style=flat-square)](#vm-verification)
[![Target](https://img.shields.io/badge/Gen5W__L-260128%20(IONIQ%206)-0969da?style=flat-square)](#architecture)
[![Language](https://img.shields.io/badge/C11-91%20KB%20%2B%2028%20KB%20ALSA%20tap-2ea44f?style=flat-square)](#quick-start)
[![Install](https://img.shields.io/badge/install-zero%20rootfs%20edits%20%2F%20reversible-6f42c1?style=flat-square)](#installation--usage)
[![License](https://img.shields.io/badge/license-GPL--3.0--or--later-blue?style=flat-square)](LICENSE)

*No external LED controller. No firmware flashing. Pure C11 daemon + lock-free ALSA audio tap driving the car's own stock dual-zone cabin lights.*

[Quick Start](#quick-start) · [How It Works](#how-it-works) · [Feature Status](#feature-status) · [EEPROM Protection](#bcm-eeprom-wear-protection--fading) · [Live API](#live-control-api) · [VM Verification](#vm-verification)

</div>

---

> [!WARNING]
> **VM-tested only — not yet tested on a physical car:**
> Everything in this repository has been reverse-engineered, cross-compiled, and verified end-to-end on a live **Gen5W_L QEMU/KVM VM** (`CE_E.EUR.S5W_L.001.001.260128`, `car_type=55`, `optUNECE=1` enforcing Smack) against captured MCU/CAN traces and live ALSA audio playback.
> **It has NOT yet been tested on a physical IONIQ 6.** Use at your own risk, always keep SSH/recovery access, and review the [BCM EEPROM Wear Protection](#bcm-eeprom-wear-protection--fading) section before choosing faster update profiles.

> [!IMPORTANT]
> **Target platform (Linux Gen5W_L `260128` + writable `/rw_data`):**
> - **Hyundai IONIQ 6** (`car_type=55`, Dual-Zone `LUT_9f3ca0`) — **VM-verified**
> - **Other Hyundai/Kia Linux Gen5W_L units** (Single/Dual-Zone, auto-mapped `LUT_9f39a0` / `LUT_9f3ca0`) — **Potentially supported (untested)**
>
> Disable OEM **Settings → Vehicle → Light → Ambient light → Link to drive mode** while `luce` is active, otherwise the BCM may override custom colors with Eco/Normal/Sport presets.

---

## Highlights

- **Signature IONIQ 6 Dual-Zone (`mode=dual`)** — **Upper strip (`0x4AD`)** tracks live vehicle speed while **Lower strip (`0x05F`, `d4=0x02`)** pulses to playing music (falling back smoothly to a speed accent when silent or on FM/DAB radio).
- **Zero-glitch Linux audio tap** — custom ALSA `extplug` ([libasound_module_pcm_tap.so](src/pcm_tap.c), `28 KB`) intercepts `main_48k` via a 4-slot lock-free shared-memory ring (`/dev/shm/ambient_pcm_ring`), covering **CarPlay (wired & wireless)**, **Android Auto**, **USB Media**, and **Bluetooth A2DP** with zero mutexes, zero blocking I/O, and full `snd_pcm_mmap_writei` support.
- **Exact OEM 64-color palette** — uses the exact 64-entry IONIQ 6 New HMC RGB wheel (`LUT_9f3ca0` / `0x9f42a0`) extracted from `AppSetup` `.rodata`, verified bit-for-bit on decoded `0x4AD`/`0x05F` CAN TX frames.
- **Zero access-control bypass** — never spoofs binary identity or circumvents `micommanager_userspace`'s `binary_list`; a tiny bind-mounted QML bridge in the resident `AppSetup` process executes its own native `modelUsm` setters (including the mandatory `120 ms` CAN idle-reset frames).
- **Tiny pure C11 footprint** — `luced` (`91 KB`) + `libasound_module_pcm_tap.so` (`28 KB`), cross-compiled for `x86_64-linux-gnu.2.25` with `-mcpu=x86_64` (Apollo Lake SSE4.2 safe, **0 AVX/AVX2 instructions**).
- **Zero rootfs edits & 100% reversible** — lives in `/rw_data/luce/` with runtime tmpfs bind-mounts under `/run/luce/`, auto-restores your original saved ambient colors on `mode=off`, and rolls back cleanly with a single script.

---

## Feature Status

| Feature | State | Details |
|---|:---:|---|
| Dual-Zone Sync (`Upper = Speed`, `Lower = Music`) | **VM Verified** | Independent `0x4AD` + `0x05F` (`d4=0x02`) CAN TX + `+120 ms` idle resets |
| Speed Sync (`0 → 165+ km/h` + optional brightness) | **VM Verified** | System D-Bus `NotifySpeedValueEvent` (`0x8393`) + passive `can0` `0x1AB` fallback |
| Music Sync (3-band DSP + AGC + beat detection) | **VM Verified** | Lock-free ALSA `extplug` tap on `main_48k` (`CarPlay / AA / USB / BT`; `0` glitches) |
| Auto-restore original user colors (`mode=off`) | **VM Verified** | Snapshots saved upper/lower/brightness via `AppSetup` before modifying anything |
| Built-in local Web Dashboard (`:8790/`) | **VM Verified** | Live RGB strip previews, audio meters, mode & wear-profile switcher, TX/hr counter |
| Zero-rootfs bind-mount install & clean rollback | **VM Verified** | `0` Smack denials under `optUNECE=1`; `luce-stop.sh` unmounts cleanly |
| **Charging Progress Glow (SoC % `red → amber → cyan → green`)** | **In Progress (v0.2)** | CAN bitfields verified (`0x2FC`/`0x0BC2FA02` SoC%, `0x326`/`0x25C`/`0x30B` AC/DC, `0x30E`/`0x3B7` kW) |
| **Regen / Acceleration Visualizer** | **In Progress (v0.2)** | Live signed dual-motor kW verified (`0x253`/`0x09425003` MG1 + `0x2D8`/`0x0B42D503` MG2, `-512..+510 kW`) |
| **Turn-Signal / Blind-Spot (BCW) / Door-Open Flash** | **In Progress (v0.2)** | Reversing exact body/safety CAN & D-Bus bitfields before wiring + VM testing |
| FM/DAB Radio audio reactivity | **Hardware Limit** | OEM FM/DAB bypasses Linux ALSA directly to external DSP/AMP; gracefully falls back to speed sync |

---

## How It Works

```mermaid
flowchart LR
  subgraph Audio["Linux Media Sources"]
    media["CarPlay · Android Auto<br/>USB Media · BT A2DP"]
  end

  subgraph ALSA["ALSA Pipeline (/run/luce/asound.conf)"]
    tap["libasound_module_pcm_tap.so<br/>(extplug on main_48k)"]
    dmix["main_48k_dmix → hw:0,2<br/>(verbatim passthrough)"]
    shm["/dev/shm/ambient_pcm_ring<br/>(4-slot lock-free SHM)"]
  end

  subgraph Bus["Vehicle Signals"]
    dbus["System D-Bus<br/>NotifySpeedValueEvent"]
    can["SocketCAN can0<br/>0x1AB · 0x455 · 0x3FD"]
  end

  subgraph Core["luce"]
    luced["luced (C11)<br/>3-band DSP · LUT_9f3ca0<br/>EEPROM wear guard"]
    qml["AppSetup QML Bridge<br/>(/run/luce/main.qml)"]
    micom["micommanager_userspace<br/>CAN 0x4AD / 0x05F"]
  end

  media --> tap
  tap -- "untouched PCM" --> dmix
  tap -. "lock-free mirror" .-> shm
  shm --> luced
  dbus --> luced
  can --> luced
  luced -- "HTTP 127.0.0.1:8790/cmd" --> qml
  qml -- "native modelUsm setters" --> micom
```

1. **Lock-free audio capture (`pcm_tap.c`):** `luce-start.sh` bind-mounts a runtime overlay onto `/etc/asound.conf` that wraps `pcm.!main_48k` with `type tap` backed by `main_48k_dmix` (auto-detecting `hw:0,2` on the real car vs `hw:0,0` on the VM). Inside `transfer()`, samples pass through verbatim via `snd_pcm_areas_copy` and are mirrored atomically into one of four SPSC producer slots in `/dev/shm/ambient_pcm_ring`.
2. **Real-time DSP & color mapping (`luced.c`):** Reads new stereo frames at 40 Hz, splits `<180 Hz` bass, `180–2400 Hz` mid, and `>2400 Hz` treble with adaptive AGC + beat onset detection, merges live speed (`NotifySpeedValueEvent` / `0x1AB`), and maps each strip to exact indices in the IONIQ 6 64-color wheel (`LUT_9f3ca0`).
3. **Sanctioned OEM CAN transmission (`luce_bridge.snippet.qml`):** Bind-mounted into `AppSetup`'s `main.qml` before `AppSetup` starts. Polls `http://127.0.0.1:8790/cmd` every `250 ms` and applies at most **one** `modelUsm` setter per tick (`usmLightsCustomColor`, `usmLightsCustomColorUpper`, `usmLightsCustomColorBottom`, `usmLightIndoorMoodBrightness`), letting `AppSetup` cleanly emit `0x4AD`/`0x05F` + its mandatory `120 ms` idle-reset frame.

---

## BCM EEPROM Wear Protection & Fading

Reverse-engineering of Gen5W_L's 3DHigh CAN stack (`AppSetup`) established two key hardware facts:
- **No volatile preview command exists:** `0x4AD` (upper/single RGB & brightness) and `0x05F` (lower RGB & dual-zone select) are persistent USM setting writes forwarded by the MCU to the BCM. (Sound Mood Lamp `0x06B` / `0x4AE` is unsupported on 3DHigh / IONIQ 6.)
- **The car's BCM/LIN LED modules already fade smoothly in hardware** (~300–500 ms PWM ramp on every single write), and the CAN protocol enforces a `120 ms` idle-reset frame after every write. `luce` therefore **never** spams multi-frame software crossfades over CAN — instead, it steps cleanly across adjacent hues and enforces strict per-zone cooldowns, hysteresis, and a rolling hourly TX cap:

| Profile | Min Interval / Zone | RGB Distance Hysteresis | Speed Hysteresis | Hourly TX Budget | Wear Rating |
|---|:---:|:---:|:---:|:---:|---|
| **`safe`** *(default)* | `2000 ms` (≤ 0.5 Hz) | ΔRGB² ≥ 1600 | ≥ 5 km/h | `1,800 / hr` | Recommended for daily driving |
| **`balanced`** | `1000 ms` (≤ 1.0 Hz) | ΔRGB² ≥ 900 | ≥ 4 km/h | `3,600 / hr` | Moderate phrase & speed transitions |
| **`pulse`** *(opt-in)* | `400 ms` (≤ 2.5 Hz) | ΔRGB² ≥ 400 | ≥ 3 km/h | `7,200 / hr` | Short demos only (`eeprom_safe: false`) |

---

## Quick Start

### 1. Build from Source (macOS / Linux)

> Requires `zig` (tested with `0.17.1`) and your own unit's target shared-library stubs (`libasound.so.2.0.0`, `libdbus-1.so.3.8.13`) in `$GEN5W_SYSROOT/lib` (default `/tmp/gen5w-sysroot/lib`).
> Proprietary unit files are **never** included in this repository.

```sh
# 1. Stage target library stubs from your own unit
mkdir -p /tmp/gen5w-sysroot/lib
scp -P 2222 <user>@<unit>:/usr/lib/libasound.so.2.0.0 /tmp/gen5w-sysroot/lib/libasound.so.2
scp -P 2222 <user>@<unit>:/usr/lib/libdbus-1.so.3.8.13 /tmp/gen5w-sysroot/lib/libdbus-1.so.3

# 2. Cross-compile & verify ABI (x86_64, GLIBC <= 2.25, 0 AVX/AVX2)
./scripts/build.sh
```

### 2. Installation & Usage

Copy `dist/`, `qml/`, `scripts/`, and `systemd/` to the unit (or VM) over SSH:

```sh
# Zero-rootfs-edit install into /rw_data/luce (manual start)
sh scripts/install.sh

# Or also install & enable systemd unit (starts before AppManager on boot)
sh scripts/install.sh --enable-systemd
```

Start, stop, or roll back anytime:

```sh
# Start manually (defaults: mode=dual, profile=safe, bright_sync=0, port=8790)
LUCE_MODE=dual LUCE_PROFILE=safe /rw_data/luce/luce-start.sh

# If starting on an already-booted unit without rebooting, restart AppSetup once
# so it loads the bind-mounted main.qml (AppLauncher respawns it automatically):
kill -TERM $(pidof AppSetup)

# Clean stop (restores original user color and unmounts all bind-mounts)
/rw_data/luce/luce-stop.sh

# Full uninstall / rollback to stock
sh scripts/rollback.sh
```

---

## Live Control API

`luced` serves both a dark-mode live web dashboard at **`http://127.0.0.1:8790/`** and a lightweight HTTP API:

| Endpoint | Purpose |
|---|---|
| `GET /` | Embedded web dashboard (mode switcher, wear profile, live RGB strip bars, bass/energy meters, TX/hr counter) |
| `GET /status` | Full JSON telemetry (`mode`, `profile`, `speed_kmh`, `audio_active`, `audio_bass/mid/high`, `upper/lower_hex`, `tx_last_hour`, `drive_link`) |
| `GET /mode?set=dual\|speed\|music\|off&profile=safe\|balanced\|pulse&bright_sync=0\|1` | Live mode, profile, and brightness-sync control |
| `GET /sim?speed=120` · `GET /sim?clear=1` | Optional parked/bench speed simulation override |

<details>
<summary><strong>Example curl / wget commands</strong></summary>

```sh
wget -qO- "http://127.0.0.1:8790/status"
wget -qO- "http://127.0.0.1:8790/mode?set=dual&profile=safe"
wget -qO- "http://127.0.0.1:8790/mode?set=speed&profile=balanced&bright_sync=1"
wget -qO- "http://127.0.0.1:8790/mode?set=music&profile=pulse"
wget -qO- "http://127.0.0.1:8790/mode?set=off"
```

</details>

---

## VM Verification

Verified end-to-end on the Gen5W_L QEMU/KVM VM (`CE_E.EUR.S5W_L.001.001.260128`, `car_type=55`, `optUNECE=1` enforcing Smack):

| Test | Input | Observed Result |
|---|---|---|
| **ABI & ISA Gate** | `scripts/build.sh` | `luced` (91 KB) & `libasound_module_pcm_tap.so` (28 KB): max `GLIBC 2.17` (`≤ 2.25`), **0 AVX/AVX2**, exact `@ALSA_0.9` symbols |
| **Speed Sync** | Micom `0x8393` (`0 → 60 → 105 → 150 km/h`) | Exact CAN `0x04ad` TX: `(0,180,255)` Ice Blue → `(0,62,255)` Cobalt → `(232,0,254)` Magenta (`B=8`) → `(254,34,0)` Fiery Red-Orange (`B=10`), each with `+120 ms` idle reset |
| **Music Sync (ALSA `extplug`)** | `aplay -D main_mixer` (`65 Hz` bass drop & `4.2+6.4 kHz` synth) | `rc=0`, `0` glitches/xruns, `>326,000` PCM frames tapped; bass drove `(130,0,255)` → `(232,0,254)` → `(255,0,72)`, treble drove `(58,255,198)` → `(255,191,123)` |
| **Dual-Zone Combo** | `120 km/h` + live bass drop | Simultaneous independent `0x04ad` (upper) + `0x005f` (`d4=0x02` Dual-Lower Track Red `(254,0,30)`), each with `+120 ms` idle reset |
| **Stability & Rollback** | Enforcing Smack + `luce-stop.sh` | **0 crashes**, **0 Smack denials**, all tmpfs bind-mounts & `/dev/shm/ambient_pcm_ring` removed cleanly |

<details>
<summary><strong>Repository Layout</strong></summary>

```
luce/
├── include/
│   ├── alsa_extplug_min.h     # Target-verified ALSA 1.2.1.2 extplug ABI
│   ├── ambient_shm.h          # Lock-free 4-slot SPSC SHM ring header
│   ├── dbus_min.h             # Minimal libdbus-1 ABI declarations
│   └── palette.h              # Exact IONIQ 6 64-color LUT_9f3ca0 + LUT_9f39a0
├── src/
│   ├── pcm_tap.c              # Zero-glitch ALSA extplug plugin (libasound_module_pcm_tap.so)
│   └── luced.c                # Pure C11 daemon (DSP, D-Bus, SocketCAN, wear guard, HTTP UI)
├── qml/
│   └── luce_bridge.snippet.qml # AppSetup QML modelUsm bridge (tmpfs bind-mounted)
├── scripts/
│   ├── build.sh               # Cross-compile + GLIBC/AVX verification gate
│   ├── install.sh             # Zero-rootfs install into /rw_data/luce
│   ├── rollback.sh            # Complete uninstall to stock
│   ├── luce-start.sh          # Runtime tmpfs bind-mounts + daemon launch
│   └── luce-stop.sh           # Color restore + clean stop & unmount
├── systemd/
│   └── luce.service           # Optional boot unit (Before=AppManager.service)
├── LICENSE                    # GPL-3.0-or-later
└── README.md
```

</details>

---

## License

[GPL-3.0-or-later](LICENSE)
