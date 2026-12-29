# Changelog

## v0.4.0 - 2026-12-29

- Fixed CarPlay media audio disconnects (`SETUP -6722`) and `mediamanager` watchdog restarts caused by the ALSA tap falling back to `hw:0,0` (`bt_pcm`) during early boot: `luce-start.sh` now preserves LG's factory `pcm.main_48k` definition verbatim as `pcm.luce_orig_main_48k`, only remapping to `hw:0,0` on QEMU `Dummy PCM`, and exposes an on-screen Audio-reactive ALSA tap toggle in Settings (`alsa_tap=0|1` / `no_alsa_tap`) (#3).
- Added native movable Home Screen tile support across `eco3.0`, `new2.0`, and `genesis` themes with OEM-matched Hyundai, Kia, and Genesis icons, automatic 3rd-page overflow, boot ordering after `ioniqapp.service` so `IONIQ/Kia Control`, `Terminal`, and `luce` tiles coexist cleanly, and live `Phone Projection -> Apple CarPlay / Android Auto` tile-swap sync (#2, #3).
- Added Kia single-zone ambient light detection (`listLightsColor` dual-zone check with automatic fallback to `usmLightsCustomColor`) and extended the `AppSetup` bridge across `eco3.0`, `new2.0`, and `genesis` (#1).
- Hardened Gen5W_L ABI and CI/release packaging: replaced `fstat()` with `lseek(fd, 0, SEEK_END)`, enforced `-mno-avx -mno-avx2 -mno-bmi -mno-bmi2 -mno-lzcnt`, added zero-sysroot clean-room ALSA/D-Bus link stubs to `scripts/build.sh`, labeled `/dev/shm/ambient_pcm_ring` with Smack `*`, and added GitHub Actions CI + ready-to-use USB install/uninstall `.zip` releases.
