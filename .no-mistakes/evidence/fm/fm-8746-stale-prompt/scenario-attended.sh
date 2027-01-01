. "$(dirname "$0")/driver.sh" "$1"
echo "=== SETTING PRESENT, captain present (attended)"
new_home att attended; : > "$H/config/supervision-host-prompt-refresh"; rule RULE-A; start
wake "first wake"; show
rule RULE-B; wake "prompt changed"; show
for n in 1 2; do echo "turn $n wake message carries the captain's words: $(grep -c 'demo export must stay CSV' "$H/argv.$n")"; done
echo "--- host.out"; cat "$H/host.out"
stop; finish
