#!/bin/bash
# The whole regression suite. Headless tests first, then the ones that need a (virtual) display.
# Usage: tools/all.sh [--quick]   (--quick skips the long soak and placement audit)
cd "$(dirname "$0")/.."
fail=0
run() { # name, seconds, args...
  local name="$1" secs="$2"; shift 2
  local out; out=$(T=$secs N=400 tools/t.sh "$name" "$@" 2>&1)
  local res; res=$(echo "$out" | grep -E "^TEST " | tail -1)
  local errs; errs=$(grep -cE "SCRIPT ERROR" "out/$name.log")
  if [[ "$res" == *": ok" && "$errs" == 0 ]]; then echo "  ok    $name $*"; else echo "  FAIL  $name $* ($res, script errors: $errs)"; fail=1; fi
}
tools/check.sh | grep -vE "dev.gd:23|check done"
run move 90
run combat 90
run audio 60
run duel 240
run bossmoves 200
run markers 120
run perf 200
# traversal: the model's jump tables against the hero, every generated level proven, every promised move played
run envelope 300
run locks 120
if [ "$1" != "--quick" ]; then
  run reach 1200 --seeds=6 --objects=1
  run traverse 900 --combos=7 --seeds=2 --all=1
  run audit 500
  run soak 590 --secs=60
else
  run reach 300 --seeds=2
  run traverse 300 --combos=7 --seeds=1
fi
run realinput 180 --gfx
run flow 300 --gfx
run bossrun 280 --gfx
for b in undercroft cistern foundry belfry; do
  rec=standard; [ $b = undercroft ] && rec=start; [ $b = belfry ] && rec=boss
  run stage 180 --gfx --biome=$b --recipe=$rec
done
[ $fail = 0 ] && echo "ALL OK" || echo "FAILURES"
exit $fail
