# driver: real firstmate scripts, fixture no-mistakes/gh/gh-axi, private tmux socket
export PATH="/usr/bin:/bin:/var/folders/m7/v02n8pqn167dn42b0vdb3l4h0000gn/T/fm-tmuxbuild.1ZpnEW/prefix/bin:$PATH"
WT_SRC={run-worktree}
unset NO_MISTAKES_GATE FM_GATE_REFUSE_BYPASS FM_ROOT_OVERRIDE FM_STATE_OVERRIDE FM_DATA_OVERRIDE FM_CONFIG_OVERRIDE FM_PROJECTS_OVERRIDE
PR=https://github.com/o/r/pull/7
g() { git -c user.email=lab@example.test -c user.name=lab -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"; }
new_lab() { # <code-root> <flags...>
  CODE=$1; shift
  LAB=$(mktemp -d "${TMPDIR:-/tmp}/fm-lab.XXXXXX"); "$WT_SRC/bin/fm-lab-home.sh" create "$LAB" >/dev/null
  mkdir -p $LAB/tmux $LAB/fix $LAB/ghcfg $LAB/nm
  for f in "$@"; do : > "$LAB/config/$f"; done
  g init -q -b fm/feat "$LAB/wt"; ( cd $LAB/wt; g commit -q --allow-empty -m base; g commit -q --allow-empty -m work )
  # pipeline rebased the run: head is a sibling of the task copy HEAD
  HEAD_SHA=$(cd $LAB/wt; g commit-tree 'HEAD^{tree}' -p 'HEAD~1' -m rebased)
  ( cd $LAB/wt; g update-ref refs/remotes/origin/fm/feat HEAD; g remote add origin "$LAB/wt" 2>/dev/null )
  cat > $LAB/fix/no-mistakes <<SH
#!/usr/bin/env bash
echo "no-mistakes \$*" >> $LAB/fix/calls.log
case "\${1:-} \${2:-}" in
  "axi ") cat $LAB/fix/home ;;
  "axi status") cat $LAB/fix/status ;;
  "daemon status") echo "  ● daemon running (pid 4242)" ;;
  "axi logs"|"runs "*) : ;;
  *) exit 1 ;;
esac
SH
  for t in gh gh-axi; do printf '#!/usr/bin/env bash\necho "%s $*" >> %s/fix/gh.log\nexit 1\n' $t $LAB > $LAB/fix/$t; done
  chmod +x $LAB/fix/no-mistakes $LAB/fix/gh $LAB/fix/gh-axi
  export PATH="$LAB/fix:$PATH" GH_CONFIG_DIR=$LAB/ghcfg GH_TOKEN=fixture-not-a-token NM_HOME=$LAB/nm FM_HOME=$LAB TMUX_TMPDIR=$LAB/tmux
  [ "$(command -v gh)" = "$LAB/fix/gh" ] && [ "$(command -v gh-axi)" = "$LAB/fix/gh-axi" ] || { echo FIXTURE-NOT-FIRST; exit 9; }
  printf 'count: 0\n' > $LAB/fix/home; : > $LAB/fix/status
  unset TMUX
  tmux -L fm-lab new-session -d -s primary -n fm-wg "printf 'finished, awaiting review'; exec sleep 3000"
  export TMUX="$(tmux -L fm-lab display -p '#{socket_path},#{pid},0')"
  printf 'window=primary:fm-wg\nkind=ship\nharness=claude\nworktree=%s/wt\npr=%s\n' $LAB $PR > $LAB/state/wg.meta
}
status() { printf '%s\n' "$@" >> $LAB/state/wg.status; echo "  status += $*"; }
run_working() { printf 'run:\n  id: "01RUN"\n  branch: fm/feat\n  status: running\n  head: "%s"\n  pr: "%s"\nsteps[2]{step,status,findings,duration_ms}:\n  test,running,0,0\n  ci,pending,0,0\n' $HEAD_SHA $PR > $LAB/fix/status; home_row; echo "  [run] 01RUN executing"; }
home_row() { printf 'count: 1 of 1 total\nruns[1]{id,branch,status,head,pr}:\n  "01RUN",fm/feat,running,%s,"%s"\n' $HEAD_SHA $PR > $LAB/fix/home; }
park() { # <ask-user|auto-fix> <opened-epoch>
  printf 'run:\n  id: "01RUN"\n  branch: fm/feat\n  status: running\n  head: "%s"\n  pr: "%s"\n  findings[1]{id,severity,file,line,action,description}:\n    test-1,warning,,,%s,live validation inconclusive\ngate:\n  step: test\n  status: awaiting_approval\nsteps[3]{step,status,findings,duration_ms}:\n  rebase,completed,0,0\n  test,awaiting_approval,1,0\n  ci,pending,0,0\n' $HEAD_SHA $PR $1 > $LAB/fix/status; home_row
  sqlite3 $LAB/nm/state.sqlite "CREATE TABLE IF NOT EXISTS runs (id TEXT PRIMARY KEY, awaiting_agent_since INTEGER); INSERT OR REPLACE INTO runs VALUES ('01RUN',$2);"
  echo "  [run] 01RUN parked at test ($1 finding), opening stamp $2"; }
crew() { echo "  crew-state: $("$CODE/bin/fm-crew-state.sh" wg 2>&1)"; }
# arm the real watcher repeatedly until one arm stays quiet for $1 seconds
watch() {
  local quiet=${1:-6} out=$LAB/fix/watch.out i n=0
  while [ $n -lt 6 ]; do
    FM_POLL=1 FM_SIGNAL_GRACE=1 FM_STALE_ESCALATE_SECS=2 FM_HEARTBEAT=9000 FM_CHECK_INTERVAL=9000 "$CODE/bin/fm-watch.sh" >$out 2>&1 &
    local pid=$!
    for ((i=0;i<quiet*10;i++)); do kill -0 $pid 2>/dev/null || break; sleep 0.1; done
    if kill -0 $pid 2>/dev/null; then kill $pid; wait $pid 2>/dev/null; echo "  watcher: quiet for ${quiet}s"; return; fi
    wait $pid; echo "  watcher exit $?: $(grep -v '^$' $out | head -4)"
    local drained ack
    drained=$("$CODE/bin/fm-wake-drain.sh" 2>&1)
    printf '%s\n' "$drained" | grep -E 'check|stale|signal' | grep -v WAKE_ACK | sed 's/^/    queued: /' | cut -c1-260
    ack=$(printf '%s\n' "$drained" | sed -n 's/.*run bin\/fm-wake-drain.sh \(--ack-through .*\)$/\1/p' | tail -1)
    [ -z "$ack" ] || "$CODE/bin/fm-wake-drain.sh" $ack >/dev/null 2>&1
    n=$((n+1))
  done
}
end_lab() { echo "  gh fixture calls: $(cat $LAB/fix/gh.log 2>/dev/null | sort | uniq -c | tr '\n' ';')"; tmux -L fm-lab kill-server 2>/dev/null; rm -rf "$LAB"; }
PAUSED="paused: PR $PR green, waits on the maintainer until 2099-01-01T00:00Z"
DONE="done: PR $PR checks green"
step() { echo; echo "## $*"; }
reopen() { run_working; watch 6; park $1 $(date +%s); watch 7; }
unhead() { HEAD_SHA=$(git -C $LAB/wt rev-parse HEAD); }
markers() { echo "  gate markers in state/: $(cd $LAB/state; ls -a | grep -E 'wait-gate|parked-gate' | tr '\n' ' ')"; }
