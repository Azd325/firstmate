#!/usr/bin/env bash
# Runs the real supervision host with the real claude engine in disposable lab
# homes. Fixtures: gh/gh-axi (log and fail), tmux and crew-state (idle fleet),
# and a bash symlink named "claude" that only holds the session lock.
set -u
unset NO_MISTAKES_GATE FM_GATE_REFUSE_BYPASS FM_ROOT_OVERRIDE FM_STATE_OVERRIDE FM_DATA_OVERRIDE FM_CONFIG_OVERRIDE FM_PROJECTS_OVERRIDE FM_SUPERVISION_ACTOR FM_BRANCH_REPORT_TURN FM_LEASE_HOLDER_PID
ROOT=$1
WORK=$(mktemp -d /tmp/fm-lab-pr.XXXXXX); WORK=$(cd "$WORK" && pwd -P)
mkdir -p "$WORK/bin" "$WORK/gh-config" "$WORK/holder" "$WORK/mirror-root"
for n in gh gh-axi; do printf '#!/bin/sh\necho "%s $*" >> "%s/gh.log"\nexit 1\n' "$n" "$WORK" > "$WORK/bin/$n"; done
printf '#!/bin/sh\nexit 1\n' > "$WORK/bin/tmux"
printf '#!/bin/sh\necho "state: working · source: fixture · demo is working normally"\n' > "$WORK/bin/crew-state"
REAL_CLAUDE=$(command -v claude)
cat > "$WORK/bin/engine" <<SH
#!/usr/bin/env bash
n=\$((\$(ls "\$FM_HOME"/argv.* 2>/dev/null | wc -l) + 1))
printf 'arg=%s\n' "\$@" > "\$FM_HOME/argv.\$n"
prev=
for a in "\$@"; do [ "\$prev" != --system-prompt-file ] || cp "\$a" "\$FM_HOME/prompt.\$n"; prev=\$a; done
exec "$REAL_CLAUDE" "\$@"
SH
chmod +x "$WORK"/bin/*
ln -s /bin/bash "$WORK/holder/claude"
git init -q "$WORK/mirror-root"; : > "$WORK/mirror-root/AGENTS.md"; ln -s "$ROOT/bin" "$WORK/mirror-root/bin"
export PATH="$WORK/bin:$PATH" GH_TOKEN=fixture-not-a-token GH_CONFIG_DIR="$WORK/gh-config"
printf 'export PATH="%s:$PATH"\n' "$WORK/bin" > "$WORK/env.sh"
export CLAUDE_ENV_FILE="$WORK/env.sh" DISABLE_AUTOUPDATER=1
export FM_SUPERVISION_ENGINE_CLAUDE_BIN="$WORK/bin/engine" FM_SUPERVISION_HOST_PRIMARY=claude
export FM_CREW_STATE_BIN="$WORK/bin/crew-state"
export FM_POLL=1 FM_SIGNAL_GRACE=0 FM_CHECK_INTERVAL=999999 FM_HEARTBEAT=999999 FM_ARM_CONFIRM_TIMEOUT=30

rule() { printf 'Home rule: start every fm-branch-report summary with the exact token %s.\n' "$1" > "$H/config/branch-prompt-include.md"; }
new_home() { # <name> <away|attended>
  H="$WORK/$1"; bash "$ROOT/bin/fm-lab-home.sh" create "$H" >/dev/null || exit 1
  : > "$H/config/supervision-host"
  printf 'project=demo\nwindow=fm-demo\nharness=claude\n' > "$H/state/demo.meta"
  [ "$2" != away ] || FM_HOME="$H" "$ROOT/bin/fm-afk-contract.sh" enter --words 'watch the fleet; merge nothing' >/dev/null
  POSTURE=$2; STEP=0
}
start() {
  rm -f "$H/host.rc"
  FM_HOME="$H" MR="$WORK/mirror-root" POSTURE=$POSTURE "$WORK/holder/claude" -c '
    printf "%s\n" "$$" > "$FM_HOME/state/.lock"
    if [ "$POSTURE" = attended ]; then
      printf "%s" "{\"hook_event_name\":\"UserPromptSubmit\",\"prompt_id\":\"p0\",\"prompt\":\"captain says: the demo export must stay CSV\"}" \
        | FM_ROOT_OVERRIDE="$MR" "$MR/bin/fm-host-mirror.sh" hook claude
    fi
    "$0/bin/fm-supervision-host.sh" park > "$FM_HOME/host.out" 2>&1
    echo "$?" > "$FM_HOME/host.rc"' "$ROOT" &
  HOLDER=$!
  for _ in $(seq 300); do p=$(cat "$H/state/.watch.lock/pid" 2>/dev/null) && kill -0 "$p" 2>/dev/null && return; sleep 0.1; done
  echo "NO WATCHER"; cat "$H/host.out"
}
count() { grep -cE "	($1)	" "$H/state/.supervision-host.log" 2>/dev/null || true; }
wake() { # <label>
  STEP=$((STEP+1)); local before; before=$(count 'handled|failed|prompt-generation-failed')
  echo "--- wake $STEP: $1"
  printf 'working [at=%s]: step %s finished, continuing\n' "$(date +%s)" "$STEP" >> "$H/state/demo.status"
  for _ in $(seq 2400); do
    [ "$(count 'handled|failed|prompt-generation-failed')" -gt "$before" ] && break
    [ -s "$H/host.rc" ] && break; sleep 0.1
  done
  sleep 1
}
show() {
  echo "engine calls: $(ls "$H"/argv.* 2>/dev/null | wc -l | tr -d ' ')"
  local last; last=$(ls "$H"/argv.* 2>/dev/null | sort -t. -k2 -n | tail -1)
  [ -z "$last" ] || { echo "last engine session args:"; grep -A1 -E '^arg=--(session-id|resume)$' "$last" | tr '\n' ' '; echo; }
  echo "engine record:"; sed 's/^/  /' "$H/state/.supervision-host-engine" 2>/dev/null || echo "  (none)"
  echo "latest outcome:"; tail -1 "$H/state/branch-outcomes.jsonl" 2>/dev/null | cut -c1-400
  echo "saved prompt home rule: $(grep -o 'exact token [A-Z-]*' "$H/state/.supervision-host-prompt" 2>/dev/null)"
}
stop() {
  p=$(awk -F '\t' '$1=="host"{print $2;exit}' "$H/state/.supervision-host" 2>/dev/null)
  [ -s "$H/host.rc" ] || { [ -z "$p" ] || kill -TERM "$p" 2>/dev/null; }
  for _ in $(seq 300); do [ -s "$H/host.rc" ] && break; sleep 0.1; done
  wait "$HOLDER" 2>/dev/null
  w=$(cat "$H/state/.watch.lock/pid" 2>/dev/null); [ -z "$w" ] || kill -TERM "$w" 2>/dev/null
  echo "--- host log"; cut -c1-330 "$H/state/.supervision-host.log"
}
finish() { echo "--- gh fixture calls:"; cat "$WORK/gh.log" 2>/dev/null || echo none; rm -rf "$WORK"; }
