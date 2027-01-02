#!/bin/zsh
# tools/check-clicking.sh [WAY ...]   the click test (Sources/ClickTest.swift), each window in a process of its own, four at a time.
# ONLY="Finder Podcasts" keeps to those windows. WAY is names, prompt, choose, first or steps; all of them if left out. RUNS=3 tries each request three times. Nothing is clicked.
cd "$(dirname "$0")/.."
[[ -z "$APP" && -n $(find Sources -newer "Code Cat.app/Contents/MacOS/CodeCat" -print -quit) ]] && { print -u2 "The app is older than its source. Run ./build.sh first."; exit 2; }
app="${APP:-Code Cat.app}/Contents/MacOS/CodeCat"; out=$(mktemp -d); trap 'rm -rf "$out"' EXIT
ways=($@); (( $#ways )) || ways=(names prompt choose first steps)
for way in $ways; do
  for w in ${=ONLY:-Mail Preview Notes- Calculator Safari Notes Photos Calendar Finder Podcasts}; do
    while (( ${#jobstates} >= 4 )); do sleep 0.3; done
    { perl -e 'alarm shift; exec @ARGV' ${LIMIT:-280} "$app" --check-clicking --runs ${RUNS:-1} --ways $way --only "$w" -v ${=FLAGS} > "$out/$way-$w" 2>&1 || print "FAIL $way in $w stopped early" >> "$out/$way-$w" } &
  done
done
wait
cat "$out"/* | grep -vE '^Model|^$|right first time' | grep -vE ' of [0-9]+: right|typical$'
print; grep -h '^Model' "$out"/*(.[1]); print "\n✓ right first time   ✗ would have clicked the wrong thing   · clicked nothing\n"
cat "$out"/* | perl -ne 'if (/^(\w+ .+?)\s+of \d+: (.*)/) { my ($k, $r) = ($1, $2); my $i = 0; $t{$k}[$i++] += $_ for $r =~ /(\d+)/g } END { for (sort keys %t) { my @n = @{$t{$_}}; my $all = 0; $all += $_ for @n; printf "%-24s of %d: right %d  asked right %d  nothing %d  asked wrong %d  WRONG %d\n", $_, $all, @n } }'
grep -h 'typical$' "$out"/* | sort
