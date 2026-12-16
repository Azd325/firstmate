#!/usr/bin/env bash
# usage: differential.sh <repo> <base-fm-backend.sh> <rounds> <seed>
# Builds the index in a base-code shell and a head-code shell over one home, mutates it, compares.
set -u
REPO=$1 BASE=$2 ROUNDS=$3 RANDOM=$4
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
names=(a A b B ab a-b a_b a.b "a b" Z z 1 10 2 mm m-m m.m zz _x x+ x y '[q]' q)
queries() { local i; for i in 0 1 2 3 4 5 6 7; do echo "s:w$i"; echo "term$i"; echo "th$i"; done; }
write() { local r=$((RANDOM%8)); { echo "window=s:w$r"; [ $((RANDOM%3)) != 0 ] || echo "terminal=term$((RANDOM%8))"; [ $((RANDOM%4)) != 0 ] || echo "t3_thread_id=th$((RANDOM%8))"; } > "$1"; }
ask() { # <lib-loaded-shell> : prints every lookup outcome
  local q m
  while read -r q; do
    for m in '' any; do
      if fm_backend_meta_index_lookup "$q" "$S" "$m"; then echo "$q $m HIT ${FM_BACKEND_META_INDEX_HIT##*/}"; else echo "$q $m FALLBACK"; fi
    done
    echo "$q for_window=$(fm_backend_meta_for_window "$q" "$S")"
    echo "$q to_task=$(window_to_task "$q" "$S")"
  done < <(queries)
}
total=0 hits=0 falls=0 diffs=0
for ((r = 0; r < ROUNDS; r++)); do
  S="$T/$r/state"; mkdir -p "$S"
  for n in "${names[@]}"; do [ $((RANDOM%2)) = 0 ] || write "$S/$n.meta"; done
  [ $((RANDOM%10)) != 0 ] || rm -f "$S"/*.meta
  for side in base head; do
    lib=$REPO/bin/fm-backend.sh; [ $side = head ] || lib=$BASE
    cat > "$T/$side.sh" <<EOS
set -u
. "$REPO/bin/fm-backend.sh"; . "$REPO/bin/fm-classify-lib.sh"; . "$lib"
S="$S"
$(declare -f queries ask)
fm_backend_meta_index_build "\$S"
: > "$T/$side.built"
until [ -e "$T/go" ]; do sleep 0.02; done
ask
fm_backend_meta_index_clear
EOS
  done
  rm -f "$T"/go "$T"/*.built
  "$BASH" "$T/base.sh" > "$T/base.out" 2>"$T/base.err" & p1=$!
  "$BASH" "$T/head.sh" > "$T/head.out" 2>"$T/head.err" & p2=$!
  until [ -e "$T/base.built" ] && [ -e "$T/head.built" ]; do sleep 0.02; done
  stamps=("$S"/.fm-meta-index.*); [ ${#stamps[@]} != 2 ] || touch -r "${stamps[0]}" "${stamps[1]}"
  for ((k = 0; k < RANDOM % 5; k++)); do
    n=${names[$((RANDOM % ${#names[@]}))]}; f="$S/$n.meta"
    case $((RANDOM % 6)) in
      0) rm -f "$f" ;;
      1) write "$f" ;;
      2) write "$f"; touch -t 200001010000 "$f" ;;
      3) stamp=$(ls "$S"/.fm-meta-index.* 2>/dev/null | head -1); write "$f"; [ -z "$stamp" ] || touch -r "$stamp" "$f" ;;
      4) g="$S/${names[$((RANDOM % ${#names[@]}))]}.meta"; [ ! -e "$f" ] || mv -f "$f" "$g" ;;
      5) rm -f "$f"; rm -f "$S/${names[$((RANDOM % ${#names[@]}))]}.meta" ;;
    esac
  done
  : > "$T/go"; wait $p1; e1=$?; wait $p2; e2=$?
  total=$((total + $(wc -l < "$T/head.out"))); hits=$((hits + $(grep -c ' HIT ' "$T/head.out"))); falls=$((falls + $(grep -c ' FALLBACK' "$T/head.out")))
  if [ $e1 != 0 ] || [ $e2 != 0 ] || [ -s "$T/head.err" ] || ! cmp -s "$T/base.out" "$T/head.out"; then
    diffs=$((diffs+1)); echo "round $r DIFF exit=$e1/$e2"; diff "$T/base.out" "$T/head.out" | head; head -3 "$T/head.err"
  fi
done
echo "bash=$BASH_VERSION LC_ALL=${LC_ALL:-unset} rounds=$ROUNDS answers=$total hits=$hits fallbacks=$falls differing_rounds=$diffs"
