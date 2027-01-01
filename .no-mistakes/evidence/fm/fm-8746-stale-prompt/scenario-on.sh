. "$(dirname "$0")/driver.sh" "$1"
echo "=== SETTING TOGGLED AND PRESENT (away)"
new_home on away; rule RULE-A; start
wake "setting absent, rule A"; show
: > "$H/config/supervision-host-prompt-refresh"
wake "setting created while the host runs; record has no digest"; show
wake "setting present, prompt unchanged"; show
rule RULE-B; wake "setting present, prompt changed to rule B"; show
wake "setting present, prompt unchanged again"; show
echo "=== GENERATION FAILURE with setting present"
rm "$H/config/branch-prompt-include.md"; mkdir "$H/config/branch-prompt-include.md"
wake "prompt cannot be generated"
for _ in $(seq 600); do [ -s "$H/host.rc" ] && break; sleep 0.1; done
show
echo "--- host.out (handback to main)"; cat "$H/host.out"; echo "host rc: $(cat "$H/host.rc" 2>/dev/null)"
echo "queued wakes left for main:"; cut -c1-200 "$H/state/.wake-queue" 2>/dev/null
stop; finish
