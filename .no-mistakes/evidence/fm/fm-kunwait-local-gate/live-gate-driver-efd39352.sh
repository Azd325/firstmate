#!/usr/bin/env bash
# Real fm-watch.sh + fm-crew-state.sh + herdr lab pane. Synthetic: no-mistakes CLI output and run database.
set -u
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:$PATH
ROOT=$1
unset FM_STATE_OVERRIDE FM_CONFIG_OVERRIDE FM_DATA_OVERRIDE FM_PROJECTS_OVERRIDE FM_ROOT_OVERRIDE
LAB=$(mktemp -d "${TMPDIR:-/tmp}/fm-lab.XXXXXX"); "$ROOT/bin/fm-lab-home.sh" create "$LAB" >/dev/null
S=$("$ROOT/bin/fm-herdr-lab.sh" name gatewake)
cleanup() { "$ROOT/bin/fm-herdr-lab.sh" teardown "$S" >/dev/null 2>&1 || echo "teardown failed for $S"; rm -rf "$LAB"; }
trap cleanup EXIT
"$ROOT/bin/fm-herdr-lab.sh" provision "$S" >/dev/null || exit 1
H() { "$ROOT/bin/fm-herdr-lab.sh" run "$S" "$@"; }
export FM_HOME=$LAB HERDR_SESSION=$S NM_HOME=$LAB/nm
ST=$LAB/state; WT=$LAB/wt; mkdir -p "$WT" "$NM_HOME" "$LAB/fakebin"
git -C "$WT" init -q; git -C "$WT" -c user.name=l -c user.email=l@x commit -q --allow-empty -m init
git -C "$WT" checkout -q -b fm/feat-dlv
HEAD_SHA=$(git -C "$WT" rev-parse HEAD)
git -C "$WT" update-ref refs/remotes/origin/main "$HEAD_SHA"
TREE=$(git -C "$WT" hash-object -t tree -w /dev/null)
RUNHEAD=$(git -C "$WT" -c user.name=l -c user.email=l@x commit-tree "$TREE" -m rebased)
echo "run head $RUNHEAD is not on task history (task HEAD $HEAD_SHA)"
cat > "$LAB/fakebin/no-mistakes" <<'SH'
#!/usr/bin/env bash
case "${1:-} ${2:-}" in
  "axi ") printf 'count: 1 of 1 total\nruns[1]{id,branch,status,head,pr}:\n  "01RUN",fm/feat-dlv,%s,%s,"%s"\n' "$(cat $FM_HOME/runstatus)" "$(cat $FM_HOME/runhead)" "$(cat $FM_HOME/runpr)" ;;
  "axi status") cat <<T
run:
  id: "01RUN"
  branch: fm/feat-dlv
  status: $(cat $FM_HOME/runstatus)
  head: "$(cat $FM_HOME/runhead)"
  pr: "$(cat $FM_HOME/runpr)"
  findings[1]{id,severity,file,line,action,description}:
    test-1,warning,,,$(cat $FM_HOME/action),live validation inconclusive
gate:
  step: test
  status: awaiting_approval
steps[3]{step,status,findings,duration_ms}:
  rebase,completed,0,0
  test,awaiting_approval,1,0
  ci,pending,0,0
T
  ;;
  "daemon status") echo '  ● daemon running (pid 4242)' ;;
esac
SH
chmod +x "$LAB/fakebin/no-mistakes"; export PATH=$LAB/fakebin:$PATH
echo "$RUNHEAD" > "$LAB/runhead"; echo ask-user > "$LAB/action"
python3 -c 'import sqlite3,sys;d=sqlite3.connect(sys.argv[1]);d.execute("create table runs(id text, awaiting_agent_since integer)");d.execute("insert into runs values(\"01RUN\",1000)");d.commit()' "$NM_HOME/state.sqlite"
stamp() { python3 -c 'import sqlite3,sys;d=sqlite3.connect(sys.argv[1]);d.execute("update runs set awaiting_agent_since=?",(int(sys.argv[2]),));d.commit()' "$NM_HOME/state.sqlite" "$1"; }
out=$(H workspace create --cwd "$WT" --label gatewake --no-focus)
PANE=$(printf '%s' "$out" | jq -r '.result.root_pane.pane_id')
H pane run "$PANE" "clear; echo finished, awaiting review" >/dev/null
sleep 2
reset_task() { # status-line pr runstatus
  rm -rf "$ST"; mkdir -p "$ST"; rm -f "$LAB/config/"parked-gate-wake
  echo "$2" > "$LAB/runpr"; echo "$3" > "$LAB/runstatus"
  printf 'window=%s:%s\nbackend=herdr\nherdr_session=%s\nherdr_pane_id=%s\nworktree=%s\nkind=ship\nharness=claude\npr=https://github.com/o/r/pull/7\n' "$S" "$PANE" "$S" "$PANE" "$WT" > "$ST/wg.meta"
  g=$("$ROOT/bin/fm-busy-event.sh" arm "$ST" wg); "$ROOT/bin/fm-busy-event.sh" apply "$ST" wg idle --gen "$g" --source claude-hook --event stop >/dev/null
  printf '%b\n' "$1" > "$ST/wg.status"
}
ack() {
  "$ROOT/bin/fm-wake-drain.sh" >/dev/null 2>"$LAB/drain.err"
  a=$(sed -n 's/^WAKE_ACK_REQUIRED:.*--ack-through \([0-9]*\) --recovery-generation \(.*\)$/\1 \2/p' "$LAB/drain.err")
  [ -z "$a" ] || "$ROOT/bin/fm-wake-drain.sh" --ack-through ${a% *} --recovery-generation ${a#* } >/dev/null 2>&1
}
supervise() { # seconds
  local end=$((SECONDS+$1)) all=$LAB/wakes pid
  : > "$all"
  while [ $SECONDS -lt $end ]; do
    FM_POLL=1 FM_SIGNAL_GRACE=1 FM_CHECK_INTERVAL=999999 FM_HEARTBEAT=999999 FM_SECONDMATE_LIVENESS_SECS=99999999 FM_STALE_ESCALATE_SECS=3 \
      "$ROOT/bin/fm-watch.sh" > "$LAB/out" 2>"$LAB/err" & pid=$!
    while kill -0 $pid 2>/dev/null && [ $SECONDS -lt $end ]; do sleep 0.5; done
    if kill -0 $pid 2>/dev/null; then kill $pid; wait $pid 2>/dev/null; else wait $pid; fi
    grep -E '^(check|signal|stale|heartbeat):' "$LAB/out" >> "$all"
    ack
  done
  echo "  wakes in ${1}s: $(wc -l < "$all" | tr -d ' ') (gate wakes: $(grep -c 'validation gate after\|gate parked' "$all"))"
  sed 's/^/    /' "$all"
}
cs() { echo "  crew-state: $("$ROOT/bin/fm-crew-state.sh" wg)"; }
P7=https://github.com/o/r/pull/7
DONE="done: PR $P7 checks green"
echo "== 1 done + gate on delivered PR";   reset_task "$DONE" $P7 running; cs; supervise 20
echo "== 2 same gate, keep supervising";   supervise 12
echo "== 3 resumed and parked again between reads (new stamp, identical line)"; stamp 2000; supervise 12
echo "== 4 declared paused wait + gate";   reset_task "paused: PR $P7 green, waits on maintainer until 2099-01-01T00:00Z" $P7 running; cs; supervise 20
echo "== 5 adversarial: newest status working"; reset_task "$DONE\nworking: addressing review feedback" $P7 running; cs; supervise 15
echo "== 6 adversarial: run is on another PR"; reset_task "$DONE" https://github.com/o/r/pull/8 running; cs; supervise 15
echo "== 7 adversarial: run already finished"; reset_task "$DONE" $P7 completed; cs; supervise 15
echo "== 8 upstream config/parked-gate-wake armed + paused + gate"; reset_task "paused: waiting on CI" $P7 running; : > "$LAB/config/parked-gate-wake"; supervise 25
echo "== 9 adversarial: symlinked status file"; reset_task "$DONE" $P7 running; mv "$ST/wg.status" "$LAB/status-target"; ln -s "$LAB/status-target" "$ST/wg.status"; supervise 15
echo "== 10 armed home, same gate reopened (new stamp, identical line)"; reset_task "paused: waiting on CI" $P7 running; : > "$LAB/config/parked-gate-wake"; stamp 3000; supervise 20; echo "  -- reopen:"; stamp 4000; supervise 15
echo "== 11 armed home, agent-fixable gate (upstream flag does not report it)"; reset_task "paused: waiting on CI" $P7 running; : > "$LAB/config/parked-gate-wake"; echo auto-fix > "$LAB/action"; cs; supervise 20; echo ask-user > "$LAB/action"
echo "== 12 armed home, tick reports while working, gate reopens before any done/paused read"; reset_task "working: validating" $P7 running; : > "$LAB/config/parked-gate-wake"; stamp 5000; supervise 15; echo "  -- reopen, then paused:"; stamp 6000; printf "paused: waiting on CI\n" >> "$ST/wg.status"; supervise 15
echo "== pane"; H pane read "$PANE" | tail -5
