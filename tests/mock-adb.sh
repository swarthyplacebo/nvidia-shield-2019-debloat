#!/usr/bin/env bash
# A fake `adb` that behaves like a 2019 SHIELD for the commands the scripts use. State lives in $MOCK_DIR.
set -u
D="${MOCK_DIR:?set MOCK_DIR}"
SER="192.168.1.50:5555"
mkdir -p "$D"
[ -f "$D/installed.txt" ] || printf '%s\n' \
  com.nvidia.stats com.nvidia.feedback com.nvidia.diagtools com.google.android.feedback \
  android.autoinstalls.config.nvidia com.nvidia.tegrazone3 com.android.gallery3d com.android.printspooler \
  com.google.android.videos com.google.android.backdrop com.google.android.tv com.nvidia.shield.smbserver \
  com.google.android.katniss com.nvidia.ota com.nvidia.NvCPLUpdater com.nvidia.shieldtech.hooks \
  com.google.android.gms com.google.android.tvlauncher com.google.android.tvrecommendations \
  com.nvidia.shield.remote.server com.android.keychain com.google.android.apps.mediashell > "$D/installed.txt"
touch "$D/disabled.txt"
echo "$*" >> "$D/calls.log"

if [ "${1:-}" = "-s" ]; then shift 2; fi
cmd="${1:-}"; shift || true
case "$cmd" in
  start-server|disconnect) exit 0 ;;
  connect) touch "$D/connected"; echo "connected to $1"; exit 0 ;;
  devices)
    echo "List of devices attached"
    [ -f "$D/connected" ] && printf '%s\tdevice\n' "$SER"
    exit 0 ;;
  shell)
    sub="${1:-}"; shift || true
    case "$sub" in
      getprop)
        case "$1" in
          ro.product.device) echo "${MOCK_DEVICE:-mdarcy}" ;;
          ro.product.manufacturer) echo "${MOCK_MAKER:-NVIDIA}" ;;
          ro.build.version.incremental) echo "7825230_4387.0822" ;;
          ro.product.cpu.abi) echo "arm64-v8a" ;;
        esac ;;
      pm)
        verb="${1:-}"; shift || true
        case "$verb" in
          list) # pm list packages [-d]
            if [ "${1:-}" = "list" ]; then shift; fi
            if [ "${2:-}" = "-u" ]; then { cat "$D/installed.txt"; cat "$D/hidden.txt" 2>/dev/null; } | sed 's/^/package:/'
            elif [ "${2:-}" = "-d" ] || [ "${1:-}" = "-d" ]; then sed 's/^/package:/' "$D/disabled.txt"
            else sed 's/^/package:/' "$D/installed.txt"; fi ;;
          disable-user)
            pkg="${3:-}"
            if grep -qxF -- "$pkg" "$D/installed.txt"; then
              grep -qxF -- "$pkg" "$D/disabled.txt" || echo "$pkg" >> "$D/disabled.txt"
              echo "Package $pkg new state: disabled-user"
            else echo "Unknown package: $pkg"; fi ;;
          enable)
            pkg="${3:-}"
            if grep -qxF -- "$pkg" "$D/installed.txt"; then
              grep -vxF -- "$pkg" "$D/disabled.txt" > "$D/d.tmp" || true; mv "$D/d.tmp" "$D/disabled.txt"
              echo "Package $pkg new state: enabled"
            else echo "Unknown package: $pkg"; fi ;;
        esac ;;
      cmd)
        if [ "${1:-}" = "package" ] && [ "${2:-}" = "resolve-activity" ]; then
          if [ -n "${MOCK_HOME_BROKEN:-}" ]; then echo "No activity found"
          else printf 'priority=2 preferredOrder=0\n  ActivityInfo:\n    name=com.google.android.tvlauncher.MainActivity\n'; fi
        elif [ "${1:-}" = "package" ] && [ "${2:-}" = "install-existing" ]; then
          pkg="${5:-}"
          if [ -f "$D/hidden.txt" ] && grep -qxF -- "$pkg" "$D/hidden.txt"; then
            echo "$pkg" >> "$D/installed.txt"; echo "Package $pkg installed for user: 0"
          else echo "Failure [INSTALL_FAILED_INVALID_URI]"; fi
        fi ;;
    esac ;;
esac
exit 0
