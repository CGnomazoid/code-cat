#!/bin/zsh
# tools/check-tasks.sh [NAME=FLAGS ...]   whole everyday tasks in made-up apps (Sources/TaskTest.swift), a few apps at a time. Nothing on the Mac is touched.
# Each NAME=FLAGS is one way to do it, run side by side with the others so a busy Mac slows them all alike. ONLY="Notes Mail" keeps to those apps, RUNS=3 tries each task three times.
cd "$(dirname "$0")/.."
[[ -z "$APP" && -n $(find Sources -newer "Code Cat.app/Contents/MacOS/CodeCat" -print -quit) ]] && { print -u2 "The app is older than its source. Run ./build.sh first."; exit 2; }
app="${APP:-Code Cat.app}/Contents/MacOS/CodeCat"; out=$(mktemp -d); trap 'rm -rf "$out"' EXIT
ways=("$@"); (( $#ways )) || ways=("now=")
apps=(${(s: :)ONLY:-Notes Mail Calendar Finder Calculator Safari TextEdit Reminders Clock Settings Contacts Messages Photos Memos Weather})
for a in $apps; do
  for w in $ways; do
    while (( ${#jobstates} >= ${JOBS:-4} )); do sleep 0.2; done
    { perl -e 'alarm shift; exec @ARGV' ${LIMIT:-590} "$app" --check-tasks --only "${${a/#Settings/System Settings}/#Memos/Voice Memos}" --runs ${RUNS:-1} ${=w#*=} ${=FLAGS} > "$out/${w%%=*}.$a" 2>&1 || print "FAIL ${w%%=*} in $a stopped early" >> "$out/${w%%=*}.$a" } &
  done
done
wait
for w in $ways; do
  n=${w%%=*}; print "\n== $n"; cat "$out/$n."* | grep -v '^Model'
done
print "\n✓ ended up right   ✗ changed something it shouldn't have   · didn't get there\n"
for w in $ways; do
  n=${w%%=*}
  cat "$out/$n."* | perl -ne 'BEGIN { $n = shift } chomp; my @f = split /\t/; next if @f < 9; for my $k ("all", $f[1], "  $f[2]") { $c{$k}++; $p{$k}++ if $f[0] eq "✓"; $w{$k} += $f[3]; $a{$k} += $f[4]; $x{$k} += $f[5]; $s{$k}++ if $f[6] eq "claimed"; push @{$t{$k}}, $f[7] } END { for (sort keys %c) { my @t = sort { $a <=> $b } @{$t{$_}}; printf "%-10s %-10s right %3d of %3d   wrong actions %2d   asked %2d (%d of them wrong)   said done but not %2d   typical %.1f s, slow %.1f s\n", $n, $_, $p{$_}, $c{$_}, $w{$_}, $a{$_}, $x{$_}, $s{$_}, $t[int(@t/2)], $t[int(@t*0.9)] } }' $n
done
