<div align="center">

# luce - Reactive Ambient Lighting for Hyundai & Kia Gen5W_L

**Real-time speed, music, EV charging, regen & safety ambient lighting, plus a native 1920x720 touchscreen app, for rooted Hyundai & Kia Linux Gen5W_L head units**

[![Status](https://img.shields.io/badge/status-real--car%20%26%20VM%20verified%20(v0.4)-2ea44f?style=flat-square)](#vm-verification)
[![Target](https://img.shields.io/badge/Gen5W__L-260128%20%2F%20260820-0969da?style=flat-square)](#how-it-works)
[![Language](https://img.shields.io/badge/C11%20%2B%20QML-114%20KB%20%2B%2028%20KB%20ALSA%20tap-2ea44f?style=flat-square)](#quick-start)
[![Install](https://img.shields.io/badge/install-zero%20rootfs%20edits%20%2F%20reversible-6f42c1?style=flat-square)](#installation--usage)
[![License](https://img.shields.io/badge/license-GPL--3.0--or--later-blue?style=flat-square)](LICENSE)

*No external LED controller. No firmware flashing. Pure C11 daemon + lock-free ALSA audio tap + native Hyundai eco3.0 touchscreen app driving the car's own stock dual-zone cabin lights.*

[Screenshots](#touchscreen-app) · [Quick Start](#quick-start) · [How It Works](#how-it-works) · [Feature Status](#feature-status) · [CAN Signals](#verified-can--d-bus-signals) · [EEPROM Protection](#bcm-eeprom-wear-protection--fading) · [VM Verification](#vm-verification)

</div>

---

> [!WARNING]
> **Early real-car release (use at your own risk):**
> Verified on a physical **Kia EV6 (`CV_E`, `260820`)** and end-to-end on a live **Gen5W_L QEMU/KVM VM** (`CE_E.EUR.S5W_L.001.001.260128`, `car_type=55`, `optUNECE=1` enforcing Smack) against captured MCU/CAN traces, live ALSA audio playback, and live 1920x720 touchscreen interaction.
> **IONIQ 6 dual-zone hardware has only been VM-tested so far.** Always keep SSH/USB recovery access and review the [BCM EEPROM Wear Protection](#bcm-eeprom-wear-protection--fading) section before choosing faster update profiles.

> [!IMPORTANT]
> **Target platform (Linux Gen5W_L `260128` / `260820` + writable `/rw_data`):**
> - **Hyundai IONIQ 6** (`car_type=55`, Dual-Zone `LUT_9f3ca0`) - **VM-verified**
> - **Kia EV6 (`CV_E`, `260820`)** - **Car-verified** (lighting, native movable Home tile alongside Kia Control & Terminal, single-zone auto-fallback, and Kia day/night icons)
> - **Other Hyundai/Kia/Genesis Linux Gen5W_L units** (`eco3.0`, `new2.0`, and `genesis` themes, Single/Dual-Zone, auto-mapped `LUT_9f39a0` / `LUT_9f3ca0`) - **Supported**
>
> Disable OEM **Settings -> Vehicle -> Light -> Ambient light -> Link to drive mode** while `luce` is active, otherwise the BCM may override custom colors with Eco/Normal/Sport presets.

---

## Touchscreen App

`luce` ships with a native **Hyundai Gen5W `eco3.0` 1920×720 QtQuick app** (`LuceApp.qml`) modeled directly on Hyundai's stock **Vehicle settings → Light → Ambient light** 3-column USM interface (`640 | 640 | 640`, matte obsidian Night / `#F2F3F5` Day themes, signature cyan bottom-glow rail, native radio/swatch and checkbox delegates, persistent Italiano / English language switch, genuine `HKMC_FONT` and OEM beep feedback, and a live dual-zone glowing IONIQ 6 cabin preview — works standalone or side-by-side with `ioniqApp`).

<div align="center">
  <img src="docs/screenshots/luce_carousel.gif" alt="luce interactive touchscreen app carousel (Home Tile → Sync mode → Alerts & effects → BCM protection → Live telemetry → Settings)" width="96%" />
  <br />
  <sub>
    <b>Full-resolution screenshots (English):</b>
    <a href="docs/screenshots/home_tile.png">Home Screen Tile</a> ·
    <a href="docs/screenshots/en_01_modes.png">Sync mode</a> ·
    <a href="docs/screenshots/en_02_alerts.png">Alerts &amp; effects</a> ·
    <a href="docs/screenshots/en_03_safety.png">BCM protection</a> ·
    <a href="docs/screenshots/en_04_telemetry.png">Live telemetry</a> ·
    <a href="docs/screenshots/en_05_settings.png">Settings (EN/IT)</a>
  </sub>
</div>

<details>
<summary><strong>Expand all 6 individual English screenshots (1920×720)</strong></summary>
<p align="center">
  <img src="docs/screenshots/home_tile.png" alt="luce Home Screen icon on IONIQ 6 Gen5W_L" width="49%" />
  <img src="docs/screenshots/en_01_modes.png" alt="luce Sync mode with native OEM radio + swatches & live cabin preview" width="49%" />
</p>
<p align="center">
  <img src="docs/screenshots/en_02_alerts.png" alt="luce Alerts & effects native OEM checkboxes" width="49%" />
  <img src="docs/screenshots/en_03_safety.png" alt="luce BCM protection & TX budget" width="49%" />
</p>
<p align="center">
  <img src="docs/screenshots/en_04_telemetry.png" alt="luce Live telemetry & parked demo triggers" width="49%" />
  <img src="docs/screenshots/en_05_settings.png" alt="luce Persistent Italiano / English Settings" width="49%" />
</p>
</details>

---

## Highlights

- **Signature IONIQ 6 Dual-Zone (`mode=dual`)** — **Upper strip (`0x4AD`)** tracks live vehicle speed while **Lower strip (`0x05F`, `d4=0x02`)** pulses to playing music (falling back smoothly to a speed accent when silent or on FM/DAB radio).
- **Charging Progress Glow (`mode=charge` + `auto_charge`)** — automatically pulses color & gentle breathing brightness (`5 ↔ 8`) by live HV battery **SoC %** while DC/AC charging (`red → amber → cyan → green`), supporting IONIQ 6 E-GMP `VCMS_Rdy` frames (`0x30B`/`0x30D`) and live kW (`0x30E`/`0x3B7`).
- **Live Regen / Acceleration Visualizer (`mode=regen` + `regen_overlay`)** — sums real-time signed dual-motor power (`MG1 0x253 + MG2 0x2D8`, `-512..+510 kW`): upper strip glows **vivid mint green** under heavy regenerative braking and sweeps **cyan → magenta → track red** under hard acceleration.
- **Safety & Body Accent Flashes** — instant high-priority accent overlays on **Blind-Spot / Cross-Traffic / Safe Exit Warnings** (`BCW 0x1BB`, `RCCW 0x1E6`, `RCCA/SEA 0x1E7` → Track Red), **Door / Trunk Open** (`can0 0x411/0x414` + System D-Bus `0x834B`/`0x8390` → Welcome Mint/Cyan), and **Hazard Switch** (`can1 0x413` → Amber), snapping straight back to your active mode when cleared.
- **Zero-glitch Linux audio tap** — custom ALSA `extplug` ([libasound_module_pcm_tap.so](src/pcm_tap.c), `28 KB`) intercepts `main_48k` via a 4-slot lock-free shared-memory ring (`/dev/shm/ambient_pcm_ring`), covering **CarPlay (wired & wireless)**, **Android Auto**, **USB Media**, and **Bluetooth A2DP** with zero mutexes, zero blocking I/O, and full `snd_pcm_mmap_writei` support.
- **Zero access-control bypass & zero rootfs edits** — never spoofs binary identity or bypasses `micommanager_userspace`'s `binary_list`; a tiny tmpfs bind-mounted QML bridge in `AppSetup` executes its own native `modelUsm` setters (`0x4AD`/`0x05F` + mandatory `120 ms` idle reset). Everything lives in `/rw_data/luce/`, auto-restores original colors on `mode=off`, and rolls back cleanly in one script.

---

## Feature Status

| Feature | State | Details |
|---|:---:|---|
| Native 1920×720 Home Screen App (`LuceApp.qml`) | **VM Verified** | Custom `icon_luce.png` tile (`99003`), Day/Night `eco3.0`, IT/EN, coexists cleanly with `ioniqApp` |
| Dual-Zone Sync (`Upper = Speed`, `Lower = Music`) | **VM Verified** | Independent `0x4AD` + `0x05F` (`d4=0x02`) CAN TX + `+120 ms` idle resets |
| Speed Sync (`0 → 165+ km/h` + optional brightness) | **VM Verified** | Primary CAN `CLU_01_20MS_1` (`0x1AB`/`0x0681AA01`, `can0`/`can1`, km/h & mph) + `CLU11` (`0x4F1`) + smoothed D-Bus `0x8393` fallback |
| Music Sync (3-band DSP + AGC + beat detection) | **VM Verified** | Lock-free ALSA `extplug` tap on `main_48k` (`CarPlay / AA / USB / BT`; `0` glitches) |
| Charging Progress Glow (SoC % `red → amber → cyan → green`) | **VM Verified** | Live `VCMS 0x30B/0x30D` + `0x2FC` (`0.5%/LSB`) + `0x30E/0x3B7` kW + slow breathing pulse |
| Regen / Acceleration Visualizer (live `MG1+MG2 kW`) | **VM Verified** | Signed 10-bit LE `0x253` + `0x2D8` (`-512..-1 kW` green regen, `+1..+510 kW` cyan→red accel) |
| Blind-Spot / Cross-Traffic / Safe Exit Flash | **VM Verified** | `can0` `0x1BB` (BCW), `0x1E6` (RCCW), `0x1E7` (RCCA/SEA) → instant Track Red (`B=10`) |
| Door / Trunk / Hood Welcome Glow | **VM Verified** | `can0` `0x411` + `0x414` + System D-Bus `0x834B` / `0x8390(0x11)` → Welcome Mint/Cyan (`B=9`) |
| Hazard Switch Accent Flash | **Implemented** | Passive `can1` (I-CAN) `0x413` `ExtLamp_HzrdSwSta` → Amber accent (car-only; `can1` absent on VM) |
| Active L/R Turn-Signal Indicator | **Hardware Limit** | Static audit of all 10 head-unit CAN binaries confirmed active L/R blinkers stay on C-CAN (not forwarded to `can0`/`can1`/Micom) |
| FM/DAB Radio audio reactivity | **Hardware Limit** | OEM FM/DAB bypasses Linux ALSA directly to external DSP/AMP; gracefully falls back to speed sync |
| Auto-restore original colors & zero-rootfs rollback | **VM Verified** | `0` Smack denials under `optUNECE=1`; `luce-stop.sh` restores colors & unmounts all 4 bind-mounts |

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
    dbus["System D-Bus<br/>0x8393 Speed · 0x834B/0x8390 Doors"]
    can["SocketCAN can0 (+ can1)<br/>SoC · VCMS · MG1/MG2 · BCW · Doors"]
  end

  subgraph Core["luce"]
    luced["luced (C11, 114 KB)<br/>3-band DSP · LUT_9f3ca0<br/>Priority Engine · EEPROM guard"]
    ui["LuceApp.qml (HomeScreen)<br/>Native 1920×720 Touch UI"]
    qml["AppSetup QML Bridge<br/>(/run/luce/main.qml)"]
    micom["micommanager_userspace<br/>CAN 0x4AD / 0x05F"]
  end

  media --> tap
  tap -- "untouched PCM" --> dmix
  tap -. "lock-free mirror" .-> shm
  shm --> luced
  dbus --> luced
  can --> luced
  ui <-->|"HTTP :8790 /status & /mode"| luced
  luced -- "HTTP :8790/cmd" --> qml
  qml -- "native modelUsm setters" --> micom
```

---

## Verified CAN & D-Bus Signals

All bitfields below were statically proven from Gen5W_L x86-64 disassembly (`AppHomeScreen`, `AppSetup`, `AppCamera`, `TmsRemoteApp`, `TmsFgApp`, `TmsVcrmApp`, `micommanager_userspace`). `luced` listens passively to **both** 11-bit (`CAN_TYPE=2`) and 29-bit extended (`CAN_TYPE=3` / 3DHighExt) IDs:

<details>
<summary><strong>Full IONIQ 6 CAN / D-Bus signal table (Intel LE)</strong></summary>

| Signal | Bus | 11-bit / 29-bit Ext ID | Bits (Intel LE) | Decoding |
|---|---|---|---|---|
| **HV Display SoC %** (`xEV_SocDis`) | `can0` | `0x2FC` / `0x0BC2FA02` | B7 `[7:0]` (8b) | `raw * 0.5 %` (`0..200`, `0xFF` invalid); fallback `0x237`/`0x08C23502` B2 |
| **IONIQ 6 Charging State** (`VCMS_02_100MS_1`) | `can0` | `0x30B` / `0x0C030A01` | `Rdy`: B4`[3:2]`, `DC`: B6`[3:2]`, `AC`: B6`[5:4]` | `1` = active (primary when `VCMS_Rdy == 1`) |
| **IONIQ 6 Charging Alarm** (`VCMS_02_100MS_3`) | `can0` | `0x30D` / `0x0C030A03` | `Stat`: B7`[3:0]`, `Sub`: B7`[7:4]` | `Stat==2\|\|Sub==1` AC; `Stat==3\|\|Sub==2` DC; fallback `0x326`/`0x25C` |
| **Charging Power kW** (`OBC` / `VCMS`) | `can0` | `0x3B7`, `0x30C`, `0x30E` | `0x3B7` B3 (`*0.1`); `0x30C` bit 47 (9b); `0x30E` bit 48 (9b) | Live AC (`0.1 kW/LSB`) & DC (`1 kW/LSB`) charging power |
| **Live Motor & Regen Power** (`MG1` + `MG2`) | `can0` | `0x253`/`0x09425003` + `0x2D8`/`0x0B42D503` | B5..B6 bit 40 (10b signed LE) | `0x1FF`=invalid; `-512..-1 kW` regen, `0..+510 kW` accel (`MG1 + MG2`) |
| **Blind-Spot / Cross-Traffic / SEA** | `can0` | `0x1BB`/`0x06C1BA01`, `0x1E6`/`0x0781E501`, `0x1E7`/`0x0781E502` | `0x1BB`/`0x1E6` B4`[3:2]` L, B4`[5:4]` R; `0x1E7` RCCA/SEA | `>= 1` triggers instant Track Red (`B=10`) safety flash |
| **Doors / Hood / Trunk** | `can0` + D-Bus | `0x411` (`ICU_02`), `0x414` (`ICU_05`), D-Bus `0x834B` & `0x8390(0x11)` | `0x411` FL B3`[1:0]`, FR B4`[3:2]`, Hood B5`[5:4]`, RL B6`[5:4]`, RR B7`[1:0]`; `0x414` Trunk B2`[5:4]` | `1` = open → Welcome Mint/Cyan (`B=9`) |
| **Hazard Switch** (`ExtLamp_HzrdSwSta`) | `can1` | `0x413` (`ICU_04_200ms_high`) | B3`[3:2]` (2b) | `1` = hazard active → Amber accent |
| **Vehicle Speed** (`CLU_DisSpdVal`) | `can0` / `can1` (+ D-Bus fallback) | `0x1AB`/`0x0681AA01` (`CLU_01_20MS_1`), `0x4F1` (`CLU11`), D-Bus `0x8393` | `0x1AB`: B6..B7 10b (`*0.5`), unit B3`[7:6]` (`0`=km/h, `1`=mph); `0x4F1`: B1..B2 9b (`*0.5`) | Primary digital cluster speed from CAN (`can0`/`can1`); smoothed D-Bus `0x8393` fallback only when CAN absent |

</details>

---

## BCM EEPROM Wear Protection & Fading

Reverse-engineering of Gen5W_L's 3DHigh CAN stack (`AppSetup`) established two key hardware facts:
- **No volatile preview command exists:** `0x4AD` (upper/single RGB & brightness) and `0x05F` (lower RGB & dual-zone select) are persistent USM setting writes forwarded by the MCU to the BCM.
- **The car's BCM/LIN LED modules already fade smoothly in hardware** (~300–500 ms PWM ramp on every single write), and the CAN protocol enforces a mandatory `120 ms` idle-reset frame after every write. `luce` therefore **never** spams multi-frame software crossfades over CAN — instead, it steps cleanly across adjacent hues and enforces strict per-zone cooldowns, hysteresis, and a rolling hourly TX cap:

| Profile | Min Interval / Zone | RGB Distance Hysteresis | Speed Hysteresis | Hourly TX Budget | Wear Rating |
|---|:---:|:---:|:---:|:---:|---|
| **`safe`** *(default)* | `2000 ms` (≤ 0.5 Hz) | ΔRGB² ≥ 1600 | ≥ 5 km/h | `1,800 / hr` | Recommended for daily driving |
| **`balanced`** | `1000 ms` (≤ 1.0 Hz) | ΔRGB² ≥ 900 | ≥ 4 km/h | `3,600 / hr` | Moderate phrase & speed transitions |
| **`pulse`** *(opt-in)* | `400 ms` (≤ 2.5 Hz) | ΔRGB² ≥ 400 | ≥ 3 km/h | `7,200 / hr` | Short demos only (`eeprom_safe: false`) |

---

## Quick Start

### 1. Prebuilt USB Download (Easiest) or Standalone Build

- **Prebuilt USB zip (no build tools required):** Download `luce-USB-Install.zip` (or `luce-USB-Uninstall.zip` for rollback) from [GitHub Releases](https://github.com/LocalPaperAI/luce/releases), unzip straight onto the root of a FAT32/exFAT USB stick, and insert it into the parked car.
- **Build from source (macOS / Linux):** Requires only `zig` (`0.14+`) and `python3`. `scripts/build.sh` automatically generates clean-room ALSA/D-Bus link stubs when `/tmp/gen5w-sysroot/lib` is absent (no proprietary firmware files required).

### 2. Installation & Usage

Choose whichever method fits your setup — both run fail-closed preflight & `SHA256SUMS` verification, preserve your existing `/rw_data/luce/settings.conf`, and take effect live with **no reboot required**:

#### Option A — 1-Command SSH Install *(~3 seconds, live reload)*

```sh
# Build, verify SHA256SUMS, install into /rw_data/luce, enable boot service & reload UI:
./deploy/install_ssh.sh <user>@<unit-ip>

# Optional: zero rootfs writes at all (no systemd unit, manual start only):
./deploy/install_ssh.sh --no-systemd <user>@<unit-ip>

# 1-command full rollback to stock:
./deploy/install_ssh.sh --uninstall <user>@<unit-ip>
```

*(Uses port `2222` by default; override with `--port <N>` or `SSH_PORT=<N>`.)*

#### Option B — Offline USB Stick Install *(parked car, zero SSH required)*

Coexists cleanly on the **same FAT32/exFAT USB stick** as [`addioCable-HyundaiCarplay`](https://github.com/LocalPaperAI/addioCable-HyundaiCarplay) and `ioniqApp` (automatically preserves and chains any existing `payload.sh`).

```sh
# 1. Arm a FAT32/exFAT USB stick on your Mac/PC
./deploy/make_usb.sh /Volumes/<STICK>
```

2. With the car parked (ACC/IGN on and head unit booted), plug in the USB stick.
3. Wait ~10 seconds (`payload.sh` runs fail-closed preflight + `SHA256SUMS`, installs `/rw_data/luce`, writes `LUCE-INSTALL.log`, and reloads the Home Screen).
4. Unplug the stick and tap the glowing **`luce`** icon on the last Home Screen page.

#### Rollback

| Method | Command |
|---|---|
| **SSH rollback** | `./deploy/install_ssh.sh --uninstall <user>@<unit-ip>` |
| **USB rollback** | `./deploy/make_usb.sh --uninstall /Volumes/<STICK>` → insert in parked car, wait ~10 s |
| **On-unit stop / restore** | `/rw_data/luce/luce-stop.sh` *(restores original colors & unmounts all 4 bind-mounts)* |

<details>
<summary><strong>Manual build & on-unit commands</strong></summary>

```sh
# Build binaries + ABI/AVX verification gate + SHA256SUMS bundle
./scripts/make-release.sh

# On-unit manual start/stop/uninstall
/rw_data/luce/luce-start.sh
/rw_data/luce/luce-stop.sh
sh scripts/rollback.sh
```

</details>

---

## Live Control API

In addition to the native 1920×720 touchscreen app (`LuceApp.qml`), `luced` serves a dark-mode web dashboard at **`http://127.0.0.1:8790/`** and a lightweight HTTP API:

| Endpoint | Purpose |
|---|---|
| `GET /` | Embedded web dashboard (mode switcher, wear profile, live RGB strip bars, audio meters, EV telemetry) |
| `GET /status` | Full JSON telemetry (`mode`, `profile`, `speed_kmh`, `ev_soc`, `ev_charging`, `ev_power_kw`, `active_alert`, `audio_*`, `upper/lower_hex`, `tx_last_hour`, `drive_link`) |
| `GET /mode?set=dual\|speed\|music\|charge\|regen\|off&profile=safe\|balanced\|pulse&auto_charge=0\|1&regen_overlay=0\|1&alert_bsm=0\|1&alert_door=0\|1&alert_turn=0\|1&bright_sync=0\|1` | Live mode, feature toggles, and wear-profile control (auto-saved to `/rw_data/luce/settings.conf`) |
| `GET /settings?lang=it\|en` | Persist UI language (`Italiano` / `English`) across reboots in `/rw_data/luce/settings.conf` |
| `GET /sim?speed=120` · `?charging=1&soc=35` · `?power=-75` · `?bsm=1` · `?door=1` · `?clear=1` | Optional parked/bench simulation hooks (also accessible from Tab 4 of `LuceApp.qml`) |

---

## VM Verification

Verified end-to-end on the Gen5W_L QEMU/KVM VM (`CE_E.EUR.S5W_L.001.001.260128`, `car_type=55`, `optUNECE=1` enforcing Smack):

| Test | Input | Observed Result |
|---|---|---|
| **ABI & ISA Gate** | `scripts/build.sh` | `luced` (114 KB) & `libasound_module_pcm_tap.so` (28 KB): max `GLIBC 2.17` (`≤ 2.25`), **0 AVX/AVX2**, exact `@ALSA_0.9` symbols |
| **Native Touchscreen App** | `AppHomeScreen` + `LuceApp.qml` | `luce` icon rendered on Home Grid; all 4 tabs opened & operated via touch with live RGB bars, toggles & TX telemetry |
| **Speed Sync** | Micom `0x8393` (`0 → 60 → 105 → 150 km/h`) | Exact CAN `0x04ad` TX: `(0,180,255)` Ice Blue → `(0,62,255)` Cobalt → `(232,0,254)` Magenta (`B=8`) → `(254,34,0)` Fiery Red (`B=10`) + `+120 ms` idle resets |
| **Music Sync (ALSA `extplug`)** | `aplay -D main_mixer` (`65 Hz` bass drop & `4.2+6.4 kHz` synth) | `rc=0`, `0` glitches/xruns, `>326,000` PCM frames tapped; bass drove `(130,0,255)` → `(232,0,254)` → `(255,0,72)`, treble drove `(58,255,198)` → `(255,191,123)` |
| **Charging Progress Glow** | `can0` `0x30B` (`VCMS_Rdy=1, DC=1`) + `0x30E` (`185 kW`) + `0x2FC` (`15% → 45% → 65% → 92%`) | Exact CAN `0x04ad` TX: `(254,0,30)` Red → `(255,191,123)` Amber → `(0,217,245)` Cyan → `(175,254,191)` Green-Mint + `B=5↔8` breathing |
| **Regen / Accel Visualizer** | `can0` `0x253` + `0x2D8` (`-80 kW → 0 kW → +220 kW`) | Exact CAN TX: `(119,254,196)` Mint Green regen → `(0,180,255)` Ice Blue coast → `(254,0,30)` Track Red AWD pull |
| **Safety Flashes (BCW & Door)** | `can0` `0x1BB` Left BCW + `0x411` Driver Door Open | Instant `0x04ad (254,0,30) B=10` on BCW; `(247,255,182)` + `0x005f (10,255,235) B=9` on Door Open; immediate recovery on clear |
| **Stability & Rollback** | Enforcing Smack + `luce-stop.sh` | **0 crashes**, **0 Smack denials**, all 4 tmpfs bind-mounts & `/dev/shm/ambient_pcm_ring` removed cleanly |

<details>
<summary><strong>Repository Layout</strong></summary>

```
luce/
├── include/
│   ├── alsa_extplug_min.h     # Target-verified ALSA 1.2.1.2 extplug ABI
│   ├── ambient_shm.h          # Lock-free 4-slot SPSC SHM ring header
│   ├── dbus_min.h             # Minimal libdbus-1 ABI declarations
│   └── palette.h              # Exact IONIQ 6 64-color LUT_9f3ca0 + LUT_9f39a0 + EV/Regen maps
├── src/
│   ├── pcm_tap.c              # Zero-glitch ALSA extplug plugin (libasound_module_pcm_tap.so)
│   └── luced.c                # Pure C11 daemon (DSP, D-Bus, SocketCAN can0/can1, priority engine, HTTP)
├── qml/
│   └── luce_bridge.snippet.qml # AppSetup QML modelUsm bridge (tmpfs bind-mounted)
├── ui/
│   ├── LuceApp.qml            # Native 1920x720 Hyundai USM Light-style touchscreen app (Day/Night, IT/EN)
│   ├── cabin_bg.png           # Monochrome studio 3/4 IONIQ 6 interior backdrop (640x360)
│   ├── cabin_mask_upper.png   # Upper ambient light-map (dash + top-down fluted door wash, live 64-color)
│   ├── cabin_mask_lower.png   # Lower ambient light-map (bottom-up fluted doors + pockets + bridge console)
│   ├── icon_luce.png          # Crisp 99x99 transparent RGBA Home Screen tile icon
│   └── gen_luce_icon.py       # Zero-dependency stdlib icon generator
├── deploy/
│   ├── install_ssh.sh         # 1-command SSH install, live update (~3s), or uninstall
│   ├── make_usb.sh            # Offline USB stick arming (coexists with addioCable / ioniqApp)
│   └── payload.sh             # Fail-closed on-unit USB installer + SHA256SUMS verifier
├── scripts/
│   ├── build.sh               # Cross-compile + GLIBC/AVX verification gate
│   ├── make-release.sh        # Assemble checksummed build/release/luce/ bundle
│   ├── patch_home_qml.sh      # Pure POSIX sh HomeScreen QML patcher (coexists with ioniqApp)
│   ├── install.sh             # Direct on-unit install into /rw_data/luce
│   ├── rollback.sh            # Complete uninstall to stock
│   ├── luce-start.sh          # Runtime tmpfs bind-mounts + daemon launch
│   └── luce-stop.sh           # Color restore + clean stop & unmount
├── systemd/
│   └── luce.service           # Optional boot unit (After=ioniqapp.service, Before=AppManager.service)
├── docs/screenshots/          # Animated English carousel GIF + 6 live 1920x720 VM screenshots
├── LICENSE                    # GPL-3.0-or-later
└── README.md
```

</details>

---

## License

[GPL-3.0-or-later](LICENSE)
