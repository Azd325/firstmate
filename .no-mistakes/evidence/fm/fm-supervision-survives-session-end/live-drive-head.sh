#!/usr/bin/env bash
# Real Claude Code on a pty, real tracked hooks from this commit; private CLAUDE_CONFIG_DIR,
# synthetic API key, unreachable API. Usage: live-drive.sh <repo>
set -u
REPO=$1
LAB=$(mktemp -d "${TMPDIR:-/tmp}/fm-lab.XXXXXX"); LAB=$(cd "$LAB" && pwd -P)
HOME_=$LAB/home; ROOT=$LAB/root; mkdir -p "$ROOT" "$LAB/cfg" "$LAB/fakebin"
"$REPO/bin/fm-lab-home.sh" create "$HOME_" >/dev/null || exit 1
git -C "$REPO" archive HEAD | tar x -C "$ROOT"; git -C "$ROOT" init -q
printf '#!/usr/bin/env bash\nexit 1\n' > "$LAB/fakebin/tmux"; chmod +x "$LAB/fakebin/tmux"
: > "$HOME_/config/supervision-host"
printf 'project=demo\nwindow=fm-demo\nharness=claude\n' > "$HOME_/state/demo.meta"
printf "#!/usr/bin/env bash\n[ -e '%s/check.go' ] || exit 0\nrm -f '%s/check.go'\necho 'daily runs due: daily-runs'\n" "$LAB" "$LAB" > "$HOME_/state/daily.check.sh"
chmod 700 "$HOME_/state/daily.check.sh"; FM_HOME="$HOME_" "$ROOT/bin/fm-check-register.sh" daily >/dev/null || exit 1
KEY=sk-ant-api03-fmsessionendlivesynthetickey000000000000
printf '{"hasCompletedOnboarding":true,"theme":"dark","customApiKeyResponses":{"approved":["%s"],"rejected":[]},"projects":{"%s":{"hasTrustDialogAccepted":true}}}\n' "${KEY: -20}" "$ROOT" > "$LAB/cfg/.claude.json"
cat > "$LAB/drive.py" <<'PY'
import os,pty,select,sys,time,fcntl,termios,struct
lab,steps,linger=sys.argv[1],sys.argv[2].split("|"),float(sys.argv[3])
env={"PATH":lab+"/fakebin:"+os.environ["PATH"],"HOME":os.environ["HOME"],"TERM":"xterm-256color","CLAUDE_CONFIG_DIR":lab+"/cfg",
 "ANTHROPIC_API_KEY":os.environ["K"],"ANTHROPIC_BASE_URL":"http://127.0.0.1:9","DISABLE_AUTOUPDATER":"1","CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC":"1",
 "FM_HOME":lab+"/home","FM_CHECK_INTERVAL":"1","FM_SUPERVISION_HOST_TURN_TIMEOUT":"40","FM_SUPERVISION_SESSION_END_RESTART_SECONDS":"2"}
if os.environ.get("TASK"): env["FM_TASK_ID"]=os.environ["TASK"]
pid,fd=pty.fork()
if pid==0:
    os.chdir(lab+"/root"); os.execvpe("claude",["claude"],env)
fcntl.ioctl(fd,termios.TIOCSWINSZ,struct.pack("HHHH",40,120,0,0))
def pump(s):
    end=time.time()+s
    while time.time()<end:
        if select.select([fd],[],[],0.2)[0]:
            try:
                if not os.read(fd,65536): return
            except OSError: return
pump(25)
print("claude pid",pid,"lock",open(lab+"~/.lock").readline().strip() if os.path.exists(lab+"~/.lock") else "none",flush=True)
for s in steps:
    if s=="ESC": os.write(fd,b"\x1b"); pump(3); os.write(fd,b"\x03"); pump(2); continue
    os.write(fd,s.encode()); time.sleep(.5); os.write(fd,b"\r"); pump(linger if s!="/exit" else 6)
for _ in range(100):
    if os.waitpid(pid,os.WNOHANG)[0]: sys.exit(0)
    time.sleep(.1)
os.kill(pid,9); sys.exit(1)
PY
session() { K=$KEY python3 -I "$LAB/drive.py" "$LAB" "$1" "${2:-6}"; echo "claude exit=$?"; }
rec=$HOME_/state/.supervision-session-end
show() { echo "keeper record: $(cut -f1,3,4 "$rec" 2>/dev/null || echo none)"; p=$(cut -f1 "$rec" 2>/dev/null); [ -n "$p" ] && ps -o pid,ppid,pgid,command -p "$p"; echo "away record: $([ -e "$HOME_/state/.afk-contract" ] && echo present || echo none)"; ps -axo pid,command | grep "$ROOT/bin/fm-" | grep -v grep; }

echo "=== 1. opt-in OFF: /exit"; session /exit; sleep 5; show
echo "=== 1b. opt-in ON, task worker (FM_TASK_ID set): /exit"; : > "$HOME_/config/supervision-host-session-end"; TASK=demo session /exit; sleep 8; show; rm -f "$HOME_/config/supervision-host-session-end"
echo "=== 2. opt-in ON: /clear only, then inspect while the same process runs"; : > "$HOME_/config/supervision-host-session-end"
( K=$KEY python3 -I "$LAB/drive.py" "$LAB" "/clear|watch the fleet for me|ESC|/exit" 8 > "$LAB/s2.out"; echo "claude exit=$?" >> "$LAB/s2.out" ) & s2=$!
sleep 33; echo "[after /clear, session alive]"; show; wait $s2; cat "$LAB/s2.out"
echo "=== 3. opt-in ON: after that session's /exit"; sleep 8; show
touch "$LAB/check.go"; sleep 90; echo "--- host log"; cat "$HOME_/state/.supervision-host.log" 2>/dev/null; echo "--- wake queue"; cat "$HOME_/state/.wake-queue" 2>/dev/null
echo "=== 4. next session starts"; old=$(cut -f1 "$rec")
( K=$KEY python3 -I "$LAB/drive.py" "$LAB" /exit 6 > "$LAB/s4.out" ) & s4=$!
sleep 18; echo "[next session alive] old keeper $old: $(kill -0 "$old" 2>/dev/null && echo alive || echo gone)"; show; wait $s4; cat "$LAB/s4.out"
# teardown
rm -f "$HOME_/config/supervision-host-session-end"
p=$(cut -f1 "$rec" 2>/dev/null); [ -z "$p" ] || kill "$p" 2>/dev/null; sleep 4
pkill -f "$LAB" 2>/dev/null; sleep 1
echo "leftover: $(pgrep -fl "$LAB" || echo none)"
rm -rf "$LAB"
