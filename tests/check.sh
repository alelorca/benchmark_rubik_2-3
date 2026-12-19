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

# The first instance works, and one of the next round is killed
engine 'sleep 0.2; mkdir first 2>/dev/null && exit 0; mkdir second 2>/dev/null && kill -9 $$; exit 0'
run $BIN --multi
check "some instances killed" "$rc $rows $(grep -c '^Error: 1 of ' "$TMP/err")" = "1 1 1"
rmdir first second

# In the round of two instances, one of them takes double time
engine 'sleep 0.3; mkdir first 2>/dev/null && exit 0; mkdir second 2>/dev/null && sleep 0.3; exit 0'
run $BIN --multi
check "error includes the variation" "$rc $(awk -F, 'NR==3 {print ($4/$3 > 0.05) ? "yes" : "no"}' "$TMP/out")" = "0 yes"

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
