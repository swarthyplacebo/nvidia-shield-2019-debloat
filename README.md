# nvidia-shield-2019-debloat

Clean up an **NVIDIA SHIELD TV (2019 tube) or SHIELD TV Pro (2019)** in a few minutes. Nothing to install, no account, no root, nothing uninstalled. The script walks you through connecting, backs up first, switches off the junk, checks that Home still works, and can undo everything.

Built on the guides by [Emil Florisse](https://florisse.nl/shield-debloat/) (the original) and [Diego Derksen](https://diegoderksen.nl/blog/Nvidia-Shield-Debloating/). They give you the package names to paste by hand; this turns that into a guided, reversible script. Full credits at the bottom.

## Run it

1. **Download** this repo (Code > Download ZIP) and unzip it.
2. **Windows:** double-click `Run-Windows.bat`. **macOS / Linux:** `bash shield-debloat.sh`.
3. **Follow the prompts.** It explains each Shield menu click, downloads Google's `adb` for you if you don't have it, connects, and asks before it changes anything.

*Connecting:* neither 2019 model has a USB port that can talk to a PC, so ADB runs over your network. "Wired" just means the Shield's Ethernet cable goes to your router. On the Shield: Settings > Device Preferences > About > press OK on **Build** 7 times, then Developer options > turn on **USB debugging** and **Network debugging**. Accept the "Allow USB debugging?" box once.

## What it changes

- **Recommended (default):** telemetry and feedback, promo and registration prompts, partner auto-installs, the GeForce NOW store app, unused preloaded apps.
- **Optional, asked one by one:** screensavers, Live Channels, idle stubs, extra keyboards, Google extras, Assistant/speech, Plex Media Server / Netflix / Prime Video / YouTube Music / Play Games.
- **Advanced, asked separately:** controller hooks and NVIDIA helper services whose job the guides don't explain.
- **Firmware updates:** your choice, a separate question, default **no**. Freezing NVIDIA's updater also freezes its security patches.

Every package, with its source, is in [`packages.tsv`](packages.tsv). That file is the only copy; the scripts, tests and CI all read it.

## What it will never touch

The original guides remove (uninstall) these; this tool leaves them alone: Play services and the Play Store, Chromecast built-in, the stock launchers, the SHIELD phone-remote services, `tvrecommendations`, the certificate store, the secure element and the contacts provider. Community reports, [matbanik's](https://gist.github.com/matbanik/7b2945ebefe21435df622752477976ad) included, tie removing things like these to breakage, and a disabled package is easy to undo while a removed one is not. The script refuses them even if a list names them, and a health check flags and repairs any of them switched off or removed earlier (`pm uninstall --user 0` leftovers come back with `--repair`).

## Undo and maintenance

| Need | Windows | macOS / Linux |
|---|---|---|
| Undo everything | `Run-Windows.bat -Restore` | `./shield-debloat.sh --restore` |
| After a SHIELD update re-enabled things | `-Check` | `--check` |
| Preview only | `-DryRun` | `--dry-run` |
| Bring back packages removed earlier | `-Repair` | `--repair` |

Every run saves a package backup and a change record in `backups/`. If Home stops resolving after a run, the script rolls itself back. Turn **Network debugging off** when you finish; it is unencrypted.

*Tip from Florisse's guide:* setting up a Shield grants an `mdarcy` app broad access to your Google account. Check your Google account's security settings and remove it, or use a dummy account.

## Status

The script logic is tested against a simulated Shield in CI on every push and weekly (PowerShell 5.1 and 7, bash). The package names come from the two guides below. On real hardware: connect, dry run and `--repair` have run on one SHIELD TV Pro (2019) on Android 9 (SHIELD Experience 8.x) with a custom launcher as Home. That Shield was already debloated, so the apply step has only been tested in the simulator. **Hardware reports are welcome:** open an issue with your model, build, and what broke or didn't.

## Credits

- **[Emil Florisse](https://florisse.nl/shield-debloat/)**: the original Shield debloat guide and package batches this list is built from.
- **[Diego Derksen](https://diegoderksen.nl/blog/Nvidia-Shield-Debloating/)**: the follow-up guide, which adds the GeForce NOW removal.
- **[matbanik](https://gist.github.com/matbanik/7b2945ebefe21435df622752477976ad)**: the safety rules (disable, don't uninstall; leave Play services, Cast and the updater alone by default).

MIT licensed, no warranty. Changing a device's software may affect its warranty or support. Not affiliated with NVIDIA.
