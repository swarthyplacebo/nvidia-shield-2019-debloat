# nvidia-shield-2019-debloat

A guided, reversible debloat for the **NVIDIA SHIELD TV (2019 tube) and SHIELD TV Pro (2019)**. It walks you through connecting over ADB, backs up first, switches off the junk, checks that Home still works, and can undo everything. No root. Nothing is uninstalled.

## Run it

1. **Download** this repo (Code > Download ZIP) and unzip it.
2. **Windows:** double-click `Run-Windows.bat`. **macOS / Linux:** `bash shield-debloat.sh`.
3. **Follow the prompts.** The script explains each Shield menu click, finds or downloads Google's `adb`, connects, and asks before it changes anything.

*Connecting:* neither 2019 model has a USB port that can talk to a PC, so ADB is always over your network. "Wired" just means the Shield's Ethernet cable goes to your router. On the Shield: Settings > Device Preferences > About > press OK on **Build** 7 times, then Developer options > turn on **USB debugging** and **Network debugging**. Accept the "Allow USB debugging?" box once.

## What it changes

- **Recommended (default):** telemetry and feedback, promo screens, partner auto-installs, factory-test apps, leftover gaming apps, unused preloaded apps.
- **Optional, asked one by one:** ambient screensaver, Live Channels, file sharing, idle stubs, extra keyboards, Google extras, Assistant/speech.
- **Advanced, asked separately:** controller hooks and NVIDIA helper services.
- **Firmware updates:** your choice, separate question, default **no**. Freezing NVIDIA's updater also freezes its security patches; most tested lists leave updates on.

The full list, with the source of every line, is [`packages.tsv`](packages.tsv). It is the only copy; the scripts, tests and CI all read it.

## What it will never touch

Play services, Play Store, Chromecast built-in, the stock launcher, the SHIELD phone-remote services, `tvrecommendations` (disable it and the phone remote fails every key), Bluetooth and controller pairing, audio and display services, certificate store, Settings. A refusal is built into the script, and a health check flags and repairs anything protected that was switched off or removed earlier (`pm uninstall --user 0` leftovers come back with `--repair`).

## Undo and maintenance

| Need | Windows | macOS / Linux |
|---|---|---|
| Undo everything | `Run-Windows.bat -Restore` | `./shield-debloat.sh --restore` |
| After a SHIELD update re-enabled things | `-Check` | `--check` |
| Preview only | `-DryRun` | `--dry-run` |
| Bring back packages removed earlier | `-Repair` | `--repair` |

Every run saves a package backup and a change record in `backups/`. If Home stops resolving after a run, the script rolls itself back. Turn **Network debugging off** when you finish; it is unencrypted.

## Why this exists (prior art)

Order of preference was use as-is, then integrate, then build. Nothing covered "Shield 2019 only, one script, no installs, guided connect", so this builds on the lists others tested.

| Project | What it is | Why not just use it |
|---|---|---|
| [CleanYourTV](https://github.com/Gathin23/cleanyourtv) (MIT, figures dated 6 Dec 2026) | AI-assisted debloat plus a custom launcher for any Android TV; has tested Shield lists | Needs Python, a JDK and Android SDK, and swaps your launcher. **Best choice if you want that.** Its Shield lists are this repo's main source. |
| [Tellyscope](https://github.com/man15h/tellyscope) (GPL-3.0) | Phone app, no PC; 330+ lists; same disable-not-uninstall rules | Says Shield is not yet tested on real hardware. Worth trying if you want no PC at all. |
| [matbanik Shield gists](https://gist.github.com/matbanik/7b2945ebefe21435df622752477976ad) (measured Sept 2026) | Agent-safe fixes for the 2019 Shield | A guide, not a tool. Its keep-list rules are built into the protected tier here. |
| [Android TV debloat toolkit](https://github.com/seun-novodev/android-tv-debloat-toolkit) (MIT) | Python GUI for TCL/Google TVs | States it is not actively maintained; not Shield-specific. |
| [Universal Android Debloater](https://github.com/0x192/universal-android-debloater) | Phone-focused GUI | No Shield list; reported discontinued. |

Public command dumps that `pm uninstall` the updater, Play services or the keychain are what this repo avoids: people report soft-bricked Shields from them.

## Status and credits

The package list comes from lists their authors tested on real 2019 Shields (SHIELD Experience 9.2.4); the script logic is tested against a simulated Shield in CI on every push and weekly. **Hardware reports are welcome:** open an issue with your model, build and what broke or didn't.

Credit: CleanYourTV contributors (lists), matbanik (keep-list rules). MIT licensed, no warranty; changing a device's software may affect its warranty or support. Not affiliated with NVIDIA.
