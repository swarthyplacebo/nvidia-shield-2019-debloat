#!/usr/bin/env bash
# Runs shield-debloat.sh against a fake adb (tests/mock-adb.sh). No Shield needed. Exit 1 on any failure.
set -u
cd "$(dirname "$0")/.."
fail=0
ok()  { echo "ok   $*"; }
bad() { echo "FAIL $*"; fail=1; }
ADBM="$PWD/tests/mock-adb.sh"; chmod +x "$ADBM"
fresh() { MOCK_DIR="$(mktemp -d)"; export MOCK_DIR; rm -rf backups; }
run() { bash shield-debloat.sh --adb "$ADBM" --ip 192.168.1.50 --yes "$@" 2>&1; }
has()  { grep -qxF -- "$1" "$MOCK_DIR/disabled.txt"; }

bash tests/check-list.sh && ok "list lint" || bad "list lint"

fresh; out="$(run)"
has com.nvidia.stats && has com.google.android.videos && ok "recommended list disabled" || bad "recommended list disabled"
for p in com.google.android.gms com.google.android.tvlauncher com.google.android.tvrecommendations com.nvidia.shield.remote.server com.android.keychain com.google.android.apps.mediashell; do
  has "$p" && bad "protected $p was disabled" || ok "protected $p untouched"
done
has com.nvidia.ota && bad "updates frozen without opt-in" || ok "updates NOT frozen by default"
has com.google.android.backdrop && bad "optional group applied without opt-in" || ok "optional groups off by default"
ls backups/changes_*.txt >/dev/null 2>&1 && ok "change record written" || bad "change record written"
ls backups/all_*.txt backups/disabled_*.txt >/dev/null 2>&1 && ok "backup written" || bad "backup written"

fresh; run --group screensaver --group livetv --freeze-updates >/dev/null
has com.google.android.backdrop && has com.google.android.tv && ok "optional groups applied on request" || bad "optional groups on request"
has com.nvidia.ota && has com.nvidia.NvCPLUpdater && ok "--freeze-updates disables the updater" || bad "--freeze-updates"
has com.google.android.katniss && bad "unrequested group applied" || ok "unrequested group left alone"

grep -vxF com.nvidia.ota "$MOCK_DIR/disabled.txt" > "$MOCK_DIR/d" ; mv "$MOCK_DIR/d" "$MOCK_DIR/disabled.txt"
run --check | grep -q 'Back on: com.nvidia.ota' && has com.nvidia.ota && ok "--check re-applies what an update undid" || bad "--check"

run --restore >/dev/null
[ ! -s "$MOCK_DIR/disabled.txt" ] && ok "--restore re-enables everything it changed" || bad "--restore left: $(cat "$MOCK_DIR/disabled.txt" | tr '\n' ' ')"

fresh; run --dry-run >/dev/null
[ ! -s "$MOCK_DIR/disabled.txt" ] && [ ! -d backups ] && ok "--dry-run changes and writes nothing" || bad "--dry-run"

fresh; out="$(MOCK_MAKER=Samsung run)"
echo "$out" | grep -q 'not NVIDIA' && [ ! -s "$MOCK_DIR/disabled.txt" ] && ok "non-NVIDIA device refused" || bad "non-NVIDIA device refused"

fresh; out="$(MOCK_HOME_BROKEN=1 run)"
echo "$out" | grep -q 'Rolled back' && [ ! -s "$MOCK_DIR/disabled.txt" ] && ok "broken Home triggers automatic rollback" || bad "rollback"

fresh; echo com.google.android.tv.remote.service > "$MOCK_DIR/hidden.txt"
echo com.android.keychain > "$MOCK_DIR/disabled.txt"
out="$(run)"
echo "$out" | grep -q 'enable com.android.keychain' && ok "health check re-enables a protected package" || bad "health check enable"

fresh; run --dry-run >/dev/null; echo com.google.android.tvlauncher > "$MOCK_DIR/disabled.txt"
run >/dev/null
has com.google.android.tvlauncher && ok "disabled stock launcher is not re-enabled (custom Home)" || bad "stock launcher re-enabled"

fresh; run --dry-run >/dev/null
grep -vxF com.nvidia.ota "$MOCK_DIR/installed.txt" > "$MOCK_DIR/i"; mv "$MOCK_DIR/i" "$MOCK_DIR/installed.txt"; echo com.nvidia.ota > "$MOCK_DIR/hidden.txt"
run --repair >/dev/null
grep -qxF com.nvidia.ota "$MOCK_DIR/installed.txt" && bad "--repair brought the updater back without asking" || ok "--repair leaves the updater alone unless asked"

[ "$fail" = 0 ] && echo "ALL PASSED" || echo "FAILURES"
exit "$fail"
