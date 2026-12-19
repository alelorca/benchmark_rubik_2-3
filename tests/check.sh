#!/bin/sh
# Tests of benchmark_rubik.pl. They replace the engine (Rubik_2^3) by small
# scripts that only wait, fail or print something, so they take a few seconds.
cd "$(dirname "$0")/.." || exit 1
SRC=$(pwd)
TMP=$(mktemp -d) || exit 1
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/a dir/rubik_2^3" "$TMP/elsewhere"
cp benchmark_rubik.pl "$TMP/a dir" && cd "$TMP/a dir" || exit 1
BIN="./benchmark_rubik.pl"
failed=0

engine(){ printf '#!/bin/sh\n%s\n' "$1" > "rubik_2^3/rubik_2^3"; chmod +x "rubik_2^3/rubik_2^3"; }
run(){ "$@" > "$TMP/out" 2> "$TMP/err"; rc=$?; rows=$(grep -vc '^Hostname' "$TMP/out"); }
check(){ # check NAME CONDITION...
  name=$1; shift
  if [ "$@" ]; then echo "ok   $name"; else echo "FAIL $name"; cat "$TMP/out" "$TMP/err"; failed=1; fi
}

engine 'echo "args: $*"; sleep 0.3'
run $BIN
check "one instance" "$rc $rows" = "0 1"
check "the log has only the engine output" "$(cat "$TMP/err")" = "args: -c -q 15"
check "error of one instance is 9/729" "$(awk -F, 'NR==2 {d = $4/$3 - 9/729; print (d < 0.0001 && d > -0.0001) ? "yes" : "no"}' "$TMP/out")" = yes
run $BIN --quiet
check "quiet" "$rc $rows $(wc -c < "$TMP/err")" = "0 1 0"
run $BIN --mutli
check "unknown option" "$rc $rows" = "1 0"
run $BIN something
check "unexpected argument" "$rc $rows" = "1 0"
cd "$TMP/elsewhere" || exit 1
run "$TMP/a dir/benchmark_rubik.pl" --quiet
check "run from another directory" "$rc $rows" = "0 1"
cd "$TMP/a dir" || exit 1

engine 'printf "the table\n" > "$2"; echo summary; sleep 0.1'
run $BIN --quiet --output="it's a file"
check "output with quiet" "$rc $(cat "it's a file")" = "0 the table"
run $BIN --multi --output=file
check "output with multi" "$rc $rows" = "1 0"

engine 'exit 3'
run $BIN
check "engine with an error" "$rc $rows" = "1 0"
engine 'kill -9 $$'
run $BIN
check "engine killed" "$rc $rows $(grep -c 'signal 9' "$TMP/err")" = "1 0 1"

# Neither the package time nor the module Sys::Hostname are needed
mkdir -p "$TMP/without/Sys"
printf '#!/bin/sh\nexit 127\n' > "$TMP/without/time"; chmod +x "$TMP/without/time"
echo 'die "not installed";' > "$TMP/without/Sys/Hostname.pm"
engine 'sleep 0.5'
run env PATH="$TMP/without:$PATH" PERL5LIB="$TMP/without" $BIN
check "without time and Sys::Hostname" "$rc $(awk -F, 'NR==2 {print $1}' "$TMP/out")" = "0 $(uname -n)"
check "elapsed time" "$(awk -F, 'NR==2 {print ($3 > 1100 && $3 < 1500) ? "yes" : "no"}' "$TMP/out")" = yes

# The first instance works, and one of the next round is killed
engine 'sleep 0.2; mkdir first 2>/dev/null && exit 0; mkdir second 2>/dev/null && kill -9 $$; exit 0'
run $BIN --multi
check "some instances killed" "$rc $rows $(grep -c '^Error: 1 of ' "$TMP/err")" = "1 1 1"
rmdir first second

# In the round of two instances, one of them takes double time
engine 'sleep 0.3; mkdir first 2>/dev/null && exit 0; mkdir second 2>/dev/null && sleep 0.3; exit 0'
run $BIN --multi
check "error includes the variation" "$rc $(awk -F, 'NR==3 {print ($4/$3 > 0.05) ? "yes" : "no"}' "$TMP/out")" = "0 yes"

# Limit of instances
engine 'sleep 0.1'
runs(){ awk -F, 'NR>1 {printf "%s ", $2}' "$TMP/out"; }
run $BIN --multi
all=$(runs)
run $BIN --multi --max-instances=3
check "limit of instances" "$rc $(runs)" = "0 $(for n in $all; do [ $n -lt 3 ] && printf '%s ' $n; done)3 "
run $BIN --multi --max-instances=1
check "limit of one instance" "$rc $(runs)" = "0 1 "
run $BIN --multi --max-instances=100000
check "limit over the maximum" "$rc $(runs)" = "0 $all"
for wrong in 0 -2 abc; do
  run $BIN --multi --max-instances=$wrong
  check "limit rejects $wrong" "$rc $rows" = "1 0"
done
run $BIN --max-instances=2
check "limit without multi" "$rc $rows" = "1 0"

# Calibration. The engine always takes about the same, so the result of the same
# machine has to be close to the score given
near(){ awk -v a="$1" -v b="$2" 'BEGIN {print (a > 0.75*b && a < 1.25*b) ? "yes" : "no"}'; }
field(){ awk -F, -v row="$1" -v name="$2" 'NR==1 {for (i=1; i<=NF; i++) if ($i == name) c=i; if (!c) print "missing"} NR==row+1 {print $c}' "$TMP/out"; }
engine 'sleep 0.5'
cpus=$(grep -c ^processor /proc/cpuinfo)
cores=$(awk -F: '/^physical id/ {p=$2} /^core id/ && !((p,$2) in c) {c[p,$2]; n++} END {print n+0}' /proc/cpuinfo)
[ "$cores" -gt 0 ] || cores=$cpus
run $BIN --alternative
check "alternative without calibration" "$rc $rows" = "1 0"
for wrong in HS23 HS23: HS23:0 HS23:abc XX:10 GB6:-5; do
  run $BIN --calibrate=$wrong
  check "calibrate rejects $wrong" "$rc $(ls calibration.csv 2>/dev/null)" = "1 "
done
run $BIN --calibrate=GB6:10 --multi
check "calibrate with multi" "$rc $(ls calibration.csv 2>/dev/null)" = "1 "
run $BIN --calibrate=GB6:1000
check "calibrate GB6 with one instance" "$rc $(field 1 N_threads) $(wc -l < calibration.csv)" = "0 1 2"
run $BIN --calibrate=HS23:800
check "calibrate HS23 with all the CPUs" "$rc $(field 1 N_threads) $(wc -l < calibration.csv)" = "0 $cpus 3"
run $BIN
check "default columns do not change" "$(head -1 "$TMP/out")" = "Hostname,N_threads,Total_HS06,Err_Total_HS06,Avg_HS06,Err_Avg_HS06,CPU(%)"
run $BIN --alternative
check "GB6 of the same machine" "$rc $(near "$(field 1 GB6)" 1000)" = "0 yes"
check "HS23 of one instance" "$(near "$(field 1 HS23)" $((800/cpus)))" = yes
# 9/729 of 1000
check "error with one model" "$(near "$(field 1 Err_GB6)" 12)" = yes
run $BIN --alternative --multi
check "GB6 of several instances without GB6M" "$rc $(near "$(field 2 GB6)" $((1000*$(field 2 N_threads))))" = "0 yes"
check "error of GB6 of several instances" "$(awk -v e="$(field 2 Err_GB6)" 'BEGIN {print (e > 0) ? "yes" : "no"}')" = yes
run $BIN --calibrate=GB7:500
check "calibrate GB7 with one instance" "$rc $(field 1 N_threads) $(wc -l < calibration.csv)" = "0 1 4"
run $BIN --alternative
check "GB6 and GB7 are separate" "$(near "$(field 1 GB6)" 1000) $(near "$(field 1 GB7)" 500)" = "yes yes"
run $BIN --calibrate=GB7M:1500
check "calibrate GB7M with one instance" "$rc $(field 1 N_threads) $(wc -l < calibration.csv)" = "0 1 5"
run $BIN --alternative --multi
row=$(awk -F, -v n="$cpus" 'NR>1 && $2==n {print NR-1}' "$TMP/out")
check "GB7 matches both scores" "$rc $(near "$(field 1 GB7)" 500) $(near "$(field "$row" GB7)" 1500)" = "0 yes yes"
check "GB7M has no column" "$(grep -c GB7M "$TMP/out")" = 0
awk -F, 'NR==2 {OFS=","; $5 = $5*1.5; $6 = "Another model"; print}' calibration.csv >> calibration.csv.new
cat calibration.csv.new >> calibration.csv
run $BIN --alternative
# Two models with coefficients 1 and 1.5: average 1.25, deviation 0.354
check "error between models" "$(near "$(field 1 GB6)" 1250) $(near "$(field 1 Err_GB6)" 354)" = "yes yes"
cp calibration.csv saved.csv
# Three models in the curve 7290*P^-0.2 for one instance and n^0.7 for several.
# The ratios to the HS06 of one instance do not depend on the time
header=$(head -1 saved.csv)
echo "$header" > calibration.csv
for p in 4 8 32; do
  awk -v p=$p 'BEGIN {c = 7290*p^-0.2; printf "GB7,1,1,1,%.6f,M%d,%d,x\nGB7M,1,1,1,%.6f,M%d,%d,x\n", c, p, p, c*p^0.7, p, p}' >> calibration.csv
done
curve(){ awk -v a="$(field "$1" GB7)" -v b="$(field 1 Total_HS06)" -v n="$(field "$1" N_threads)" -v p="$cores" \
  'BEGIN {if (n > p) n = p; r = 10*p^-0.2*n^0.7; print (a/b > 0.995*r && a/b < 1.005*r) ? "yes" : "no"}'; }
run $BIN --alternative --multi
last=$(($(wc -l < "$TMP/out") - 1))
check "curve for one instance" "$rc $(curve 1)" = "0 yes"
check "curve for two instances" "$(field 2 N_threads) $(curve 2)" = "2 yes"
check "curve for all the CPUs" "$(curve "$row")" = yes
check "limit at the physical cores" "$(curve "$last") $([ "$(field "$last" GB7)" = "$(field "$row" GB7)" ] && echo same)" = "yes same"
check "no error for an exact curve" "$(awk -v e="$(field "$last" Err_GB7)" -v v="$(field "$last" GB7)" 'BEGIN {print (e < 0.001*v) ? "yes" : "no"}')" = yes
printf '%s\n' "$header" "GB7,1,1,1,7290,A,4,x" "GB7M,1,1,1,29160,B,4,x" > calibration.csv
run $BIN --alternative
check "GB7M without GB7 of the same CPU" "$rc $rows" = "1 0"
mv saved.csv calibration.csv
echo "GB6,nonsense" >> calibration.csv
run $BIN --alternative
check "wrong calibration file" "$rc $rows" = "1 0"
engine 'exit 1'; rm calibration.csv
run $BIN --calibrate=GB6:1000
check "no calibration if the engine fails" "$rc $(ls calibration.csv 2>/dev/null)" = "1 "

mv "rubik_2^3" gone
run $BIN
check "no engine" "$rc $rows" = "1 0"

printf 'all:\n\t@echo message; mkdir "rubik_2^3"; printf "#!/bin/sh\\necho engine\\nsleep 0.1\\n" > "rubik_2^3/rubik_2^3"; chmod +x "rubik_2^3/rubik_2^3"\n' > Makefile
run $BIN
check "the engine is made if missing" "$rc $rows $(cat "$TMP/err")" = "0 1 engine"
rm -r "rubik_2^3"; printf 'all:\n\t@echo no compiler; exit 1\n' > Makefile
run $BIN
check "the engine can not be made" "$rc $rows $(grep -c '^no compiler' "$TMP/err")" = "1 0 1"

version=$(sed -n 's/^VERSION:=//p' "$SRC/Makefile")
check "same version in both files" "$($BIN --version | sed 's/.* //')" = "$version"
exit $failed
