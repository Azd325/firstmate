#!/usr/bin/env bash
# usage: watcher-cycle.sh <repo-root> <label> <records>
# Real bin/fm-watch.sh in a marked lab home; only the tmux binary is a stand-in (busy, changing panes).
set -u
REPO=$1 LABEL=$2 N=$3
LAB=$(mktemp -d "${TMPDIR:-/tmp}/fm-lab.XXXXXX"); "$REPO/bin/fm-lab-home.sh" create "$LAB" >/dev/null || exit 1
mkdir -p "$LAB/fakebin"
cat > "$LAB/fakebin/tmux" <<'SH'
#!/usr/bin/env bash
case "${1:-}" in
  list-windows) for ((i = 1000; i < 1000 + FAKE_N; i++)); do echo "fm-t$i"; done ;;
  capture-pane) case "$*" in *fm-t1000\ *|*fm-t1000) date +%s.%N >> "$CYCLE_LOG" ;; esac; echo "output $RANDOM $RANDOM"; echo "esc to interrupt" ;;
  display-message) case "$*" in *pane_current_command*) echo claude ;; *) exit 1 ;; esac ;;
  *) exit 1 ;;
esac
SH
printf '#!/bin/sh\necho "state: working · source: pane · lab"\n' > "$LAB/fakebin/crew-state"
chmod +x "$LAB/fakebin/"*
for ((i = 1000; i < 1000 + N; i++)); do printf 'window=lab:fm-t%s\nkind=ship\nharness=claude\n' "$i" > "$LAB/state/t$i.meta"; done
env -u NO_MISTAKES_GATE -u FM_GATE_REFUSE_BYPASS -u FM_ROOT_OVERRIDE -u FM_STATE_OVERRIDE -u FM_DATA_OVERRIDE -u FM_CONFIG_OVERRIDE -u FM_PROJECTS_OVERRIDE -u TMUX -u HERDR_ENV \
  CYCLE_LOG="$LAB/cycles" PATH="$LAB/fakebin:$PATH" FAKE_N="$N" FM_HOME="$LAB" FM_CREW_STATE_BIN="$LAB/fakebin/crew-state" \
  FM_POLL=1 FM_SIGNAL_GRACE=1 FM_CHECK_INTERVAL=999999 FM_HEARTBEAT=999999 \
  "$REPO/bin/fm-watch.sh" > "$LAB/watch.out" 2>&1 &
pid=$!
echo "== $LABEL: $N records"
for ((k = 0; k < 12000; k++)); do [ "$(wc -l 2>/dev/null < "$LAB/cycles" || echo 0)" -ge 3 ] && break; kill -0 $pid 2>/dev/null || break; sleep 0.1; done
awk 'NR>1 { printf "full cycle %d took %.1fs\n", NR-1, $1-p } { p=$1 }' "$LAB/cycles"
start=$(date +%s)
echo "done: lab task finished" >> "$LAB/state/t$((999 + N)).status"
for ((k = 0; k < 3000; k++)); do kill -0 $pid 2>/dev/null || break; sleep 0.1; done
kill -0 $pid 2>/dev/null && { echo "watcher did not wake"; kill $pid; }
wait $pid; echo "watcher exit=$? after $(( $(date +%s) - start ))s"
sed "s|$LAB|\$LAB|g" "$LAB/watch.out"
echo "leftover index stamps: $(ls -A "$LAB/state" | grep -c fm-meta-index)"
rm -rf "$LAB"
