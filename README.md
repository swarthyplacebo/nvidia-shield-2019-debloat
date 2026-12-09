# nvidia-shield-2019-debloat

Clean up an **NVIDIA SHIELD TV (2019 tube) or SHIELD TV Pro (2019)** in a few minutes. Nothing to install, no account, no root, nothing uninstalled. The script walks you through connecting, backs up first, switches off the junk, checks that Home still works, and can undo everything.

## Run it

1. **Download** this repo (Code > Download ZIP) and unzip it.
2. **Windows:** double-click `Run-Windows.bat`. **macOS / Linux:** `bash shield-debloat.sh`.
3. **Follow the prompts.** It explains each Shield menu click, downloads Google's `adb` for you if you don't have it, connects, and asks before it changes anything.

*Connecting:* neither 2019 model has a USB port that can talk to a PC, so ADB runs over your network. "Wired" just means the Shield's Ethernet cable goes to your router. On the Shield: Settings > Device Preferences > About > press OK on **Build** 7 times, then Developer options > turn on **USB debugging** and **Network debugging**. Accept the "Allow USB debugging?" box once.

## What it changes

- **Recommended (default):** telemetry and feedback, promo screens, partner auto-installs, factory-test apps, leftover gaming apps, unused preloaded apps.
- **Optional, asked one by one:** ambient screensaver, Live Channels, file sharing, idle stubs, extra keyboards, Google extras, Assistant/speech.
- **Advanced, asked separately:** controller hooks and NVIDIA helper services.
- **Firmware updates:** your choice, a separate question, default **no**. Freezing NVIDIA's updater also freezes its security patches.

Every package, with where it came from, is in [`packages.tsv`](packages.tsv). That file is the only copy; the scripts, tests and CI all read it.

## What it will never touch

Play services, Play Store, Chromecast built-in, the stock launcher, the SHIELD phone-remote services, `tvrecommendations` (disable it and the phone remote fails every key), Bluetooth and controller pairing, audio and display services, the certificate store, Settings. The script refuses these even if a list names them. A health check also flags and repairs any of them switched off or removed earlier (`pm uninstall --user 0` leftovers come back with `--repair`).

## Undo and maintenance

| Need | Windows | macOS / Linux |
|---|---|---|
| Undo everything | `Run-Windows.bat -Restore` | `./shield-debloat.sh --restore` |
| After a SHIELD update re-enabled things | `-Check` | `--check` |
| Preview only | `-DryRun` | `--dry-run` |
| Bring back packages removed earlier | `-Repair` | `--repair` |

Every run saves a package backup and a change record in `backups/`. If Home stops resolving after a run, the script rolls itself back. Turn **Network debugging off** when you finish; it is unencrypted.

## Status

The script logic is tested against a simulated Shield in CI on every push and weekly (PowerShell 5.1 and 7, bash). The package list comes from lists their authors ran on real 2019 Shields (SHIELD Experience 9.2.4). **Hardware reports are welcome:** open an issue with your model, build, and what broke or didn't.

## Credits and other tools

The package list builds on lists and rules other people tested and published:

- [CleanYourTV](https://github.com/Gathin23/cleanyourtv) (MIT): the tested `nvidia-shield-tv-2019` and `nvidia-shield-tv-pro-2019` lists. License notice in [NOTICE](NOTICE).
- [matbanik's Shield gists](https://gist.github.com/matbanik/7b2945ebefe21435df622752477976ad): the keep-list rules (disable, don't uninstall; never the updater by default, Play services or Cast).
- Other tools if you want something different: [Tellyscope](https://github.com/man15h/tellyscope), a phone app that needs no PC (its README says Shield is not yet tested on real hardware); CleanYourTV itself, which also swaps your launcher but needs Python, a JDK and the Android SDK.

MIT licensed, no warranty. Changing a device's software may affect its warranty or support. Not affiliated with NVIDIA.
