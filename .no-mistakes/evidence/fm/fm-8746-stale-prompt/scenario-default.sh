. "$(dirname "$0")/driver.sh" "$1"
echo "=== SETTING ABSENT (code: $2)"
new_home off away; rule RULE-A; start
wake "first wake, rule A"; show
rule RULE-B; wake "branch prompt changed to rule B"; show
rm "$H/config/branch-prompt-include.md"; mkdir "$H/config/branch-prompt-include.md"
wake "prompt generator would now fail"; show
echo "host exited: $([ -s "$H/host.rc" ] && echo yes || echo no)"
stop; finish
