#!/usr/bin/env bash
# NVIDIA SHIELD TV (2019) guided debloat for macOS and Linux (bash 3.2+). Windows: use Run-Windows.bat.
# Walks you through connecting over the network, backs up first, disables (never uninstalls) the packages
# in packages.tsv, checks nothing important broke, and can undo everything.
#
#   ./shield-debloat.sh                       guided
#   ./shield-debloat.sh --ip 192.168.1.50 --yes       recommended list, no questions
#   ./shield-debloat.sh --group screensaver --group livetv     add optional groups
#   ./shield-debloat.sh --freeze-updates      also stop NVIDIA firmware updates (opt-in)
#   ./shield-debloat.sh --dry-run             show what would change, change nothing
#   ./shield-debloat.sh --check               after a firmware update: re-apply what came back
#   ./shield-debloat.sh --restore             undo everything this script did
#   ./shield-debloat.sh --repair              bring back protected/updater packages removed earlier
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIST="$ROOT/packages.tsv"; BACKUP="$ROOT/backups"; PORT=5555
IP=""; SEL_GROUPS=","; FREEZE=0; MODE=run; DRY=0; YES=0; ADB="${ADB:-}"; SERIAL=""

while [ $# -gt 0 ]; do
  case "$1" in
    --ip) IP="$2"; shift ;;
    --group) SEL_GROUPS="$SEL_GROUPS$2,"; shift ;;
    --freeze-updates) FREEZE=1 ;;
    --restore) MODE=restore ;;
    --check) MODE=check ;;
    --repair) MODE=repair ;;
    --dry-run) DRY=1 ;;
    --yes) YES=1 ;;
    --adb) ADB="$2"; shift ;;
    --list) LIST="$2"; shift ;;
    -h|--help) sed -n '2,13p' "${BASH_SOURCE[0]}"; exit 0 ;;
    *) echo "Unknown option: $1 (try --help)"; exit 2 ;;
  esac
  shift
done

if [ -t 1 ]; then C_G=$'\033[32m'; C_Y=$'\033[33m'; C_R=$'\033[31m'; C_C=$'\033[36m'; C_D=$'\033[90m'; C_0=$'\033[0m'; else C_G=""; C_Y=""; C_R=""; C_C=""; C_D=""; C_0=""; fi
say()  { printf '%s\n' "$*"; }
head_() { printf '\n%s== %s%s\n' "$C_C" "$*" "$C_0"; }
die()  { printf '\n%sStopped: %s%s\n' "$C_R" "$*" "$C_0"; exit 1; }
ask() { # ask "question" y|n  -> returns 0 for yes
  local q="$1" d="$2" a hint="[y/N]"; [ "$d" = y ] && hint="[Y/n]"
  if [ "$YES" = 1 ]; then [ "$d" = y ]; return; fi
  while :; do
    read -r -p "$q $hint " a || a=""
    a="$(printf '%s' "$a" | tr 'A-Z' 'a-z')"
    [ -z "$a" ] && a="$d"
    case "$a" in y|yes) return 0 ;; n|no) return 1 ;; esac
  done
}
wait_enter() { [ "$YES" = 1 ] || read -r -p "$1" _ || true; }

A() { "$ADB" "$@" 2>&1 | tr -d '\r'; }
S() { A -s "$SERIAL" shell "$@"; }
pkgs_of() { sed -n 's/^package://p' | tr -d ' \t'; }
in_set() { printf '%s\n' "$1" | grep -qxF -- "$2"; }
safe() { printf '%s' "$1" | tr -c 'A-Za-z0-9\n' '_'; }

find_adb() {
  if [ -n "$ADB" ]; then [ -x "$ADB" ] || die "adb not executable at $ADB"; return; fi
  if command -v adb >/dev/null 2>&1; then ADB="$(command -v adb)"; return; fi
  if [ -x "$ROOT/platform-tools/adb" ]; then ADB="$ROOT/platform-tools/adb"; return; fi
  say "${C_Y}adb (Google's Android Platform Tools) is not installed.${C_0}"
  local os; case "$(uname -s)" in Darwin) os=darwin ;; *) os=linux ;; esac
  command -v curl >/dev/null 2>&1 && command -v unzip >/dev/null 2>&1 || die "Install adb (macOS: brew install android-platform-tools; Debian/Ubuntu: sudo apt install adb), then re-run."
  ask "Download it from Google (dl.google.com, about 7 MB) into this folder?" y || die "adb is required."
  curl -fsSL -o "$ROOT/platform-tools.zip" "https://dl.google.com/android/repository/platform-tools-latest-$os.zip" || die "Download failed."
  unzip -qo "$ROOT/platform-tools.zip" -d "$ROOT" && rm -f "$ROOT/platform-tools.zip"
  ADB="$ROOT/platform-tools/adb"; [ -x "$ADB" ] || die "adb is missing after download."
}

# ---- package list (parallel arrays; bash 3.2 has no associative arrays)
P_TIER=(); P_GROUP=(); P_PKG=(); G_TIER=(); G_NAME=(); G_DESC=()
read_list() {
  [ -f "$LIST" ] || die "Package list not found: $LIST (keep packages.tsv next to this script)."
  local line f1 f2 f3
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in ''|'#'*|' '*) continue ;; esac
    IFS='|' read -r f1 f2 f3 _ <<EOF
$line
EOF
    case "$f1" in
      @*) G_TIER+=("${f1#@}"); G_NAME+=("$f2"); G_DESC+=("$f3") ;;
      *) [ -n "$f3" ] && { P_TIER+=("$f1"); P_GROUP+=("$f2"); P_PKG+=("$f3"); } ;;
    esac
  done < "$LIST"
}
pkgs_where() { # tier [group]
  local i; for i in "${!P_PKG[@]}"; do
    [ "${P_TIER[$i]}" = "$1" ] || continue
    [ -z "${2:-}" ] || [ "${P_GROUP[$i]}" = "$2" ] || continue
    printf '%s\n' "${P_PKG[$i]}"
  done
}

get_devices() { A devices | awk 'NR>1 && ($2=="device"||$2=="unauthorized"||$2=="offline"){print $1" "$2}'; }
state_of() { get_devices | awk -v s="$1" '$1==s{print $2}'; }

try_connect() {
  local t="$1:$PORT" st i
  say "  Connecting to $t ..."
  say "${C_D}  adb says: $(A connect "$t")${C_0}"
  for i in 1 2 3; do
    st="$(state_of "$t")"
    case "$st" in
      device) SERIAL="$t"; return 0 ;;
      unauthorized) say "${C_Y}  Look at your TV now. A box asks \"Allow USB debugging?\". Tick \"Always allow from this computer\", then press Allow.${C_0}"
                    wait_enter "  Press Enter here after you pressed Allow"; sleep 2 ;;
      offline) A disconnect "$t" >/dev/null; A connect "$t" >/dev/null; sleep 2 ;;
      *) return 1 ;;
    esac
  done
  return 1
}

connect_shield() {
  head_ "Step 1 of 4: connect to your Shield"
  if [ -n "$IP" ]; then try_connect "$IP" || die "Could not connect to $IP. Check the IP and that Network debugging is on (run without --ip for the guided steps)."; return; fi
  local ready n; ready="$(get_devices | awk '$2=="device"{print $1}')"; n="$(printf '%s\n' "$ready" | grep -c .)"
  if [ "$n" = 1 ]; then SERIAL="$ready"; say "${C_G}Found a connected device: $SERIAL${C_0}"; return; fi
  if [ "$n" -gt 1 ]; then
    [ "$YES" = 1 ] && die "More than one device is connected. Pass --ip with your Shield address."
    printf '%s\n' "$ready" | nl -w2 -s'] ' | sed 's/^/  [/'
    local pick; while :; do read -r -p "Which one is the Shield? Number: " pick; SERIAL="$(printf '%s\n' "$ready" | sed -n "${pick}p")"; [ -n "$SERIAL" ] && return; done
  fi
  say "${C_Y}Your Shield has no USB port you can connect to a computer, so ADB runs over your home network.
\"Wired\" simply means the Shield's Ethernet cable goes to the same router as this computer. Wi-Fi works too.

On the Shield, with its remote:
  1. Settings > Device Preferences > About. Press OK on \"Build\" 7 times (\"You are now a developer\").
  2. Back out to Device Preferences > Developer options. Turn ON \"USB debugging\" and \"Network debugging\".
  3. Settings > Device Preferences > About > Status. Write down the IP address (Ethernet or Wi-Fi).
Keep the Shield awake and on the same network as this computer.${C_0}"
  local t ip
  for t in 1 2 3 4 5; do
    read -r -p "Type the Shield IP address (example 192.168.1.50): " ip
    printf '%s' "$ip" | grep -Eq '^([0-9]{1,3}\.){3}[0-9]{1,3}$' || { say "${C_R}  That does not look like an IPv4 address.${C_0}"; continue; }
    try_connect "$ip" && return
    say "${C_R}  No luck. Check: same network as this computer, Network debugging is ON, the IP is right. A Shield can change IP after a reboot.${C_0}"
  done
  die "Could not connect after 5 tries."
}

verify_shield() {
  head_ "Step 2 of 4: check this really is a Shield"
  local dev man build abi name
  dev="$(S getprop ro.product.device)"; man="$(S getprop ro.product.manufacturer)"
  build="$(S getprop ro.build.version.incremental)"; abi="$(S getprop ro.product.cpu.abi)"
  printf '%s' "$man" | grep -qi nvidia || die "This device reports manufacturer '$man', not NVIDIA. Nothing was changed."
  case "$dev" in sif) name="SHIELD TV (2019 tube)" ;; mdarcy) name="SHIELD TV Pro (2019)" ;; *) name="NVIDIA device '$dev'" ;; esac
  say "${C_G}  $name   build $build   $abi${C_0}"
  case "$dev" in sif|mdarcy) ;; *)
    say "${C_Y}  The lists were tested on the 2019 models. The 2015 and 2017 Shields run the same software, so it is probably fine, but it is less proven.${C_0}"
    ask "  Continue anyway?" n || die "Cancelled. Nothing was changed." ;;
  esac
}

INSTALLED=""; DISABLED=""; HIDDEN=""
sets() {
  INSTALLED="$(S pm list packages | pkgs_of)"; DISABLED="$(S pm list packages -d | pkgs_of)"
  local u; u="$(S pm list packages -u | pkgs_of)"
  HIDDEN="$(printf '%s\n' "$u" | grep -vxFf <(printf '%s\n' "$INSTALLED") || true)"
}

health_check() { # $1 = 1 to offer repair
  sets
  local off="" gone="" p i stock=""
  # Stock launchers are protected from this tool, but a disabled one is normal when a custom launcher is Home: report, never re-enable.
  for i in "${!P_PKG[@]}"; do
    [ "${P_TIER[$i]}" = protected ] || continue
    p="${P_PKG[$i]}"
    if [ "${P_GROUP[$i]}" = launcher ]; then in_set "$DISABLED" "$p" && stock="$stock $p"; continue; fi
    in_set "$DISABLED" "$p" && off="$off $p"
    in_set "$HIDDEN" "$p" && gone="$gone $p"
  done
  [ -n "$stock" ] && say "${C_D}  Stock launcher is off (fine while another Home app is installed; left as is):$stock${C_0}"
  if [ -z "$off$gone" ]; then say "${C_G}  Protected packages: none are switched off or removed.${C_0}"; return; fi
  [ -n "$off" ] && say "${C_Y}  Protected packages switched off:$off${C_0}"
  [ -n "$gone" ] && say "${C_Y}  Protected packages removed earlier (pm uninstall --user 0):$gone${C_0}"
  if [ "${1:-0}" = 1 ] && ask "  Re-enable / bring back what is switched off or missing?" y; then
    for p in $off; do say "    enable $p: $(S pm enable --user 0 "$p" | tr '\n' ' ')"; done
    for p in $gone; do S cmd package install-existing --user 0 "$p" | grep -q 'installed for user' && say "${C_G}    brought back $p${C_0}"; done
  fi
}

N_DONE=0; N_ALREADY=0; N_ABSENT=0; N_FAIL=0
disable_packages() { # reads package names on stdin; $1 = change file ("" for dry run)
  sets
  local prot p r; prot="$(pkgs_where protected)"
  N_DONE=0; N_ALREADY=0; N_ABSENT=0; N_FAIL=0
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    if in_set "$prot" "$p"; then say "${C_R}  refused  $p (protected)${C_0}"; continue; fi
    if ! in_set "$INSTALLED" "$p"; then say "${C_D}  skip     $p (not on this Shield)${C_0}"; N_ABSENT=$((N_ABSENT+1)); continue; fi
    if in_set "$DISABLED" "$p"; then say "${C_D}  skip     $p (already off)${C_0}"; N_ALREADY=$((N_ALREADY+1)); continue; fi
    if [ "$DRY" = 1 ]; then say "${C_C}  would    $p${C_0}"; N_DONE=$((N_DONE+1)); continue; fi
    r="$(S pm disable-user --user 0 "$p")"
    if printf '%s' "$r" | grep -q 'disabled-user'; then
      say "${C_G}  off      $p${C_0}"; N_DONE=$((N_DONE+1))
      printf '%s\n' "$p" >> "$1"; printf '%s\n' "$p" >> "$BACKUP/applied.txt"
    else say "${C_R}  FAILED   $p : $(printf '%s' "$r" | tr '\n' ' ')${C_0}"; N_FAIL=$((N_FAIL+1)); fi
  done
}

home_ok() { local r; r="$(S cmd package resolve-activity -c android.intent.category.HOME -a android.intent.action.MAIN)"; printf '%s' "$r" | grep -q 'name=[^ ]' && ! printf '%s' "$r" | grep -q 'No activity found'; }

do_restore() {
  head_ "Undo: re-enable what this script switched off"
  local files pk p r; files="$(ls "$BACKUP"/changes_*.txt 2>/dev/null || true)"
  [ -n "$files" ] && pk="$(cat $files | grep . | sort -u)" || pk=""
  [ -n "$pk" ] || { say "${C_Y}No change record found in backups/. Nothing to undo from this computer.${C_0}"; return; }
  sets
  while IFS= read -r p; do
    if ! in_set "$INSTALLED" "$p"; then
      if in_set "$HIDDEN" "$p"; then say "${C_G}  $p : $(S cmd package install-existing --user 0 "$p" | tr '\n' ' ')${C_0}"; else say "${C_D}  $p : not on this Shield, nothing to undo${C_0}"; fi
      continue
    fi
    [ "$DRY" = 1 ] && { say "${C_C}  would enable $p${C_0}"; continue; }
    say "${C_G}  $p : $(S pm enable --user 0 "$p" | tr '\n' ' ')${C_0}"
  done <<EOF
$pk
EOF
  if [ "$DRY" != 1 ]; then mkdir -p "$BACKUP/restored"; for r in $files; do mv "$r" "$BACKUP/restored/"; done; rm -f "$BACKUP/applied.txt"; fi
  say "${C_G}
Done. Restart the Shield (Settings > Device Preferences > Restart) so everything starts clean.${C_0}"
}

do_check() {
  head_ "Check: what a firmware update switched back on"
  [ -f "$BACKUP/applied.txt" ] || { say "${C_Y}No record of an earlier run on this computer (backups/applied.txt).${C_0}"; return; }
  sets
  local back="" p
  while IFS= read -r p; do [ -n "$p" ] || continue; in_set "$INSTALLED" "$p" && ! in_set "$DISABLED" "$p" && back="$back$p"$'\n'; done <<EOF
$(sort -u "$BACKUP/applied.txt")
EOF
  [ -n "$back" ] || { say "${C_G}  Everything you disabled is still off.${C_0}"; return; }
  say "${C_Y}  Back on: $(printf '%s' "$back" | tr '\n' ' ')${C_0}"
  if ask "  Switch them off again?" y; then
    mkdir -p "$BACKUP"
    printf '%s' "$back" | disable_packages "$BACKUP/changes_$(safe "$SERIAL")_$(date +%Y%m%d-%H%M%S).txt"
  fi
}

# ---------------------------------------------------------------- main
printf '%s
  NVIDIA SHIELD TV (2019) debloat
  - Nothing is uninstalled. Every change can be undone (run this again with --restore).
  - A backup of your package state is saved first, in the backups folder.
  - Only packages listed in packages.tsv are touched. Remote, casting, Play, Bluetooth and Home are protected.
%s\n' "$C_C" "$C_0"

read_list
find_adb
A start-server >/dev/null
say "${C_D}Using adb: $ADB${C_0}"
connect_shield
verify_shield

case "$MODE" in
  restore) do_restore; exit 0 ;;
  check) do_check; exit 0 ;;
  repair)
    head_ "Repair: bring back protected and updater packages"
    health_check 1; sets
    upd=""; for p in $(pkgs_where updates); do { in_set "$HIDDEN" "$p" || in_set "$DISABLED" "$p"; } && upd="$upd $p"; done
    if [ -n "$upd" ] && ask "  NVIDIA firmware updater is off or removed. Bring it back? (This turns firmware updates and security patches back on.)" n; then
      for p in $upd; do
        if in_set "$HIDDEN" "$p"; then S cmd package install-existing --user 0 "$p" | grep -q 'installed for user' && say "${C_G}  brought back $p${C_0}"
        else say "  enable $p: $(S pm enable --user 0 "$p" | tr '\n' ' ')"; fi
      done
    fi
    exit 0 ;;
esac

head_ "Step 3 of 4: choose what to switch off"
say "Health check first (so we do not build on something already broken):"
if [ "$DRY" = 1 ]; then health_check 0; else health_check 1; fi

SEL="$(pkgs_where recommended)"
say "${C_G}
Recommended (always included): telemetry, promos and factory-test apps, leftover gaming apps, unused preloaded apps.${C_0}"

ASKED_ADV=0; SKIP_ADV=0; ASKED_OPT=0; SKIP_OPT=0
for i in "${!G_NAME[@]}"; do
  t="${G_TIER[$i]}"; g="${G_NAME[$i]}"
  [ "$t" = optional ] || [ "$t" = advanced ] || continue
  take=0
  case "$SEL_GROUPS" in *",$g,"*) take=1 ;; esac
  if [ "$take" = 0 ] && [ "$YES" = 0 ] && [ "$SEL_GROUPS" = "," ]; then
    if [ "$t" = advanced ] && [ "$ASKED_ADV" = 0 ]; then ASKED_ADV=1; ask "
Review ADVANCED NVIDIA services too? (Rarely needed.)" n || SKIP_ADV=1; fi
    [ "$t" = advanced ] && [ "$SKIP_ADV" = 1 ] && continue
    if [ "$t" = optional ] && [ "$ASKED_OPT" = 0 ]; then ASKED_OPT=1; ask "
Review OPTIONAL extras one by one? (screensaver, Live Channels, file sharing, ...)" n || SKIP_OPT=1; fi
    [ "$t" = optional ] && [ "$SKIP_OPT" = 1 ] && continue
    ask "  Switch off: ${G_DESC[$i]}?" n && take=1
  fi
  [ "$take" = 1 ] && SEL="$SEL"$'\n'"$(pkgs_where "$t" "$g")"
done

freeze=$FREEZE
if [ "$freeze" = 0 ] && [ "$YES" = 0 ]; then
  say "${C_Y}
Firmware updates. You may want NVIDIA's updater off. Know the trade first:
  - It stops SHIELD Experience updates AND NVIDIA's security patches until you undo it.
  - A restore (or Settings > Apps) turns it back on. Most tested lists leave updates ON.${C_0}"
  ask "Freeze NVIDIA firmware updates?" n && freeze=1
fi
[ "$freeze" = 1 ] && SEL="$SEL"$'\n'"$(pkgs_where updates)"

SEL="$(printf '%s\n' "$SEL" | grep . | sort -u)"
say "${C_C}
$(printf '%s\n' "$SEL" | grep -c .) packages selected. Nothing is uninstalled; undo any time with --restore.${C_0}"
ask "Go ahead?" y || die "Cancelled. Nothing was changed."

head_ "Step 4 of 4: backup, apply, verify"
CHANGES=""
if [ "$DRY" != 1 ]; then
  mkdir -p "$BACKUP"; stamp="$(safe "$SERIAL")_$(date +%Y%m%d-%H%M%S)"
  S pm list packages > "$BACKUP/all_$stamp.txt"; S pm list packages -d > "$BACKUP/disabled_$stamp.txt"
  say "${C_G}  Backup saved: $BACKUP/*_$stamp.txt${C_0}"
  CHANGES="$BACKUP/changes_$stamp.txt"
fi
printf '%s\n' "$SEL" | disable_packages "$CHANGES"
say "
  switched off: $N_DONE   already off: $N_ALREADY   not on this Shield: $N_ABSENT   failed: $N_FAIL"

if [ "$DRY" != 1 ]; then
  head_ "Safety check"
  if ! home_ok; then
    say "${C_R}  Home screen did not resolve. Rolling back this run now.${C_0}"
    [ -f "$CHANGES" ] && while IFS= read -r p; do S pm enable --user 0 "$p" >/dev/null; done < "$CHANGES"
    die "Rolled back. Nothing is left switched off from this run."
  fi
  say "${C_G}  Home screen still resolves.${C_0}"
  health_check 0
  say "${C_G}
Done. Now:
  1. Restart the Shield (Settings > Device Preferences > Restart).
  2. Try: Home screen, the remote and the SHIELD phone app, your streaming apps, casting, voice search.
  3. Anything wrong? Run this again with --restore.
  4. When finished, turn OFF Network debugging in Developer options (it is unencrypted).
  5. After any SHIELD Experience update, run with --check: updates can switch packages back on.${C_0}"
fi
