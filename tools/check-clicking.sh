#!/bin/zsh
# tools/check-clicking.sh [WAY ...]   the click test (Sources/ClickTest.swift), each window in a process of its own, four at a time.
# ONLY="Finder Podcasts" keeps to those windows. WAY is names, prompt, choose or first; all of them if left out. RUNS=3 tries each request three times. Nothing is clicked.
cd "$(dirname "$0")/.."
app="Code Cat.app/Contents/MacOS/CodeCat"; out=$(mktemp -d); trap 'rm -rf "$out"' EXIT
ways=($@); (( $#ways )) || ways=(names prompt choose first)
for way in $ways; do
  for w in ${=ONLY:-Mail Preview Notes- Calculator Safari Notes Photos Calendar Finder Podcasts}; do
    while (( ${#jobstates} >= 4 )); do sleep 0.3; done
    { perl -e 'alarm shift; exec @ARGV' ${LIMIT:-280} "$app" --check-clicking --runs ${RUNS:-1} --ways $way --only "$w" -v > "$out/$way-$w" 2>&1 || print "FAIL $way in $w stopped early" >> "$out/$way-$w" } &
  done
done
wait
cat "$out"/* | grep -vE '^Model|^$|right first time' | grep -vE 'right [0-9]+/|typical$'
print; grep -h '^Model' "$out"/*(.[1]); print "\n✓ right first time   ✗ would have clicked the wrong thing   · clicked nothing\n"
cat "$out"/* | perl -ne 'if (/^(\w+ .+?)\s+right (\d+)\/(\d+)  wrong (\d+)  nothing (\d+)/) { $t{$1}[$_->[0]] += $_->[1] for [0,$2],[1,$3],[2,$4],[3,$5] } END { printf "%-24s right %d/%d  wrong %d  nothing %d\n", $_, @{$t{$_}} for sort keys %t }'
grep -h 'typical$' "$out"/* | sort
