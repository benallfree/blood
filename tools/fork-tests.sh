#!/bin/sh
# tools/fork-tests.sh: the fork's test runs. They run one `blood test` job at a time, at low priority.
#
#   tools/fork-tests.sh [-n] merge BASE    before a merge into the fork's main: the compiler and std
#                                          tests picked for BASE..HEAD, and the changed packages' tests
#   tools/fork-tests.sh [-n] full          on a new Blood version: every workspace test, once
#   tools/fork-tests.sh alone NAMES        each test named in the file NAMES by itself, up to 3 times
#   tools/fork-tests.sh stop               stop this checkout's run and the tests it started
#
# It works on the checkout it is called from. -n prints the parts and the number of tests, then stops.
# To see how plain Blood does with a failure, call this script from a checkout of plain Blood:
#
#   cd PLAIN-CHECKOUT && FORK/tools/fork-tests.sh alone FORK/target/fork-tests/DIR/new-failures.txt
#
# Logs and results are in target/fork-tests/. A second run at the same commit skips finished parts.
# Failures listed in tools/fork-known-failures.tsv, or fork-known-failures-linux.tsv on Linux, are reported apart
# from new ones.
#
# Environment: BLOOD (the binary, default `blood`), BLOOD_JOBS (default 8), FORK_TESTS_PART (test
# files in one part, default 80).
#
# Exit status: 0 no new failure, 1 new failures, 2 the run did not finish or could not start.
set -eu
# This is for sorting here. run_blood gives the tests a UTF-8 locale, because some count characters.
LC_ALL=C
export LC_ALL

tools=$(cd "$(dirname "$0")" && pwd -P)
known=$tools/fork-known-failures.tsv
[ "$(uname)" != Linux ] || known=$tools/fork-known-failures-linux.tsv
usage() { awk 'NR == 1 { next } !/^#/ { exit } { sub(/^# ?/, ""); print }' "$0"; }
die() { printf 'fork-tests: %s\n' "$*" >&2; exit 2; }
say() { printf '%s %s\n' "$(date +%T)" "$*"; }

list_only=0
[ "${1:-}" != -n ] || { list_only=1; shift; }
mode=${1:-}
case $mode in
    merge) [ $# -eq 2 ] || die "usage: $0 [-n] merge BASE" ;;
    full | stop) [ $# -eq 1 ] || die "usage: $0 $mode" ;;
    alone) [ $# -eq 2 ] && [ -r "$2" ] || die "usage: $0 alone NAMES" ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
esac

root=$(git rev-parse --show-toplevel) || die "not in a git checkout"
state=$root/target/fork-tests
pidfile=$state/pid

# Whether PID $1 is a run of this script.
is_run() {
    case $(ps -o command= -p "$1" 2>/dev/null || :) in *fork-tests.sh*) return 0 ;; *) return 1 ;; esac
}

if [ "$mode" = stop ]; then
    pid=$(cat "$pidfile" 2>/dev/null || :)
    [ -n "$pid" ] && is_run "$pid" || die "no run in $root"
    kill -TERM "$pid"
    n=0
    while is_run "$pid"; do
        n=$((n + 1))
        [ $n -le 60 ] || die "run $pid is still there after 60 s"
        sleep 1
    done
    say "stopped run $pid"
    exit 0
fi

if [ "$mode" = alone ]; then
    names=$(cd "$(dirname "$2")" && pwd -P)/$(basename "$2")
fi
base=${2:-}
cd "$root"
blood=${BLOOD:-blood}
command -v "$blood" >/dev/null || die "no $blood in PATH"
export BLOOD_TOOLCHAIN=local BLOOD_JOBS="${BLOOD_JOBS:-8}"
commit=$(git rev-parse HEAD)
mkdir -p "$state"
old=$(cat "$pidfile" 2>/dev/null || :)
if [ -n "$old" ] && [ "$old" != $$ ] && is_run "$old"; then die "run $old is already working in $root"; fi
echo $$ > "$pidfile"

# The PIDs given, everything they started, and the members of process groups those lead.
tree() {
    ps -axo pid=,ppid=,pgid= | awk -v roots="$*" '
        BEGIN { n = split(roots, r, " "); for (i = 1; i <= n; i++) mine[r[i]] = 1 }
        { pid[NR] = $1; parent[NR] = $2; group[NR] = $3 }
        END {
            do {
                more = 0
                for (i = 1; i <= NR; i++)
                    if (!(pid[i] in mine) && (parent[i] in mine || group[i] in mine)) { mine[pid[i]] = 1; more = 1 }
            } while (more)
            for (i = 1; i <= NR; i++) if (pid[i] in mine) print pid[i]
        }'
}
alive() { for p in "$@"; do ! kill -0 "$p" 2>/dev/null || echo "$p"; done; }

job=
awake=
finish() {
    rc=$?
    trap '' TERM INT HUP
    if [ -n "$job" ] && kill -0 "$job" 2>/dev/null; then
        pids=$(tree "$job")
        say "stopping $(echo $pids | wc -w | tr -d ' ') processes"
        kill -TERM $pids 2>/dev/null || :
        n=0
        while [ -n "$(alive $pids)" ] && [ $n -lt 10 ]; do n=$((n + 1)); sleep 1; done
        left=$(alive $(tree $pids))
        [ -z "$left" ] || kill -KILL $left 2>/dev/null || :
    fi
    [ -z "$awake" ] || kill "$awake" 2>/dev/null || :
    rm -f "$pidfile"
    exit $rc
}
trap finish EXIT
trap 'say "stopped by a signal"; exit 2' TERM INT HUP

# Run `blood` with a log. It is in the background so that a signal reaches this script at once; perl
# gives it back the signals a shell or nohup turns off for background commands, which tests use.
run_blood() {
    log=$1
    shift
    # The linker doesn't look in Homebrew's folder by itself. Only this package needs it to.
    libs=${LIBRARY_PATH:-}
    case "$*" in *secp256k1*) [ ! -d /opt/homebrew/lib ] || libs=/opt/homebrew/lib${libs:+:$libs} ;; esac
    perl -e '$SIG{$_} = "DEFAULT" for qw(HUP INT QUIT); exec @ARGV or die "$ARGV[0]: $!\n"' \
        env LC_ALL=en_US.UTF-8 ${libs:+"LIBRARY_PATH=$libs"} nice -n 10 "$blood" "$@" > "$log" 2>&1 < /dev/null &
    job=$!
    rc=0
    wait "$job" || rc=$?
    job=
}

# Two test runs at once slow each other down enough to make tests fail, so wait for any other one.
wait_for_others() {
    n=0
    while :; do
        others=$(ps -axo pid=,command= | awk '{ b = $2; sub(/.*\//, "", b) } b ~ /^(blood|plasma)/ && / test( |$)/ { print $1 }')
        [ -n "$others" ] || return 0
        [ $n -lt 240 ] || die "another blood test is still running after 2 hours: PID" $others
        [ $((n % 10)) -ne 0 ] || say "waiting for another blood test: PID" $others
        n=$((n + 1))
        sleep 30
    done
}

# Print `RESULT<TAB>NAME` for each test in the logs given that did not pass.
failures() {
    awk '
        /^[^ ].* \(depth [0-9]+, [A-Za-z]+\) [a-z-]+$/ { name = $0; sub(/ \(depth [0-9]+, [A-Za-z]+\) [a-z-]+$/, "", name); rows[name] = 1; next }
        /^  (fail|timeout|crash|gap|drift) cases=/ && name != "" { print $1 "\t" name; name = "" }
        /^refused / {
            # The line is `refused NAME: REASON`, and a name can hold a colon: take the longest name listed above.
            line = substr($0, 9)
            best = ""
            for (n in rows) if (length(n) > length(best) && index(line, n ":") == 1) best = n
            print "refused\t" (best == "" ? line : best)
        }
    ' "$@" | sort -u
}

total() { sed -n "s/.*listed=[0-9]*.* $2=\([0-9]*\).*/\1/p" "$1" | tail -n 1; }

command -v caffeinate >/dev/null && { caffeinate -i -w $$ & awake=$!; }

if [ "$mode" = alone ]; then
    dir=$state/alone-$(printf %.12s "$commit")
    mkdir -p "$dir"
    count=$(grep -c . "$names" || :)
    say "$count tests, one by one, at $commit in $root"
    i=0
    while IFS= read -r name <&3; do
        [ -n "$name" ] || continue
        i=$((i + 1))
        tries=0
        passed=0
        where=
        while [ $tries -lt 3 ] && [ $passed -eq 0 ]; do
            wait_for_others
            tries=$((tries + 1))
            log=$dir/$(printf %03d $i).$tries.log
            run_blood "$log" test --no-color --timeout 240 "$name"
            [ $rc -ne 0 ] || passed=1
            [ -n "$where" ] || where=$(grep -oE '[A-Za-z0-9_./-]+\.blood:[0-9]+' "$log" | head -n 1 || :)
        done
        if [ $rc -eq 2 ]; then result=refused; elif [ $passed -eq 0 ]; then result=always; elif [ $tries -gt 1 ]; then result=random; else result=passes; fi
        printf '%s\t%s\t%s\n' "$name" "$result" "$where" >> "$dir/results.tsv.new"
        say "$i/$count $result after $tries: $name"
    done 3< "$names"
    mv "$dir/results.tsv.new" "$dir/results.tsv"
    say "results: $dir/results.tsv"
    exit 0
fi

[ -z "$(git status --porcelain)" ] || die "$root has uncommitted changes; commit them first"
dir=$state/$mode-$(printf %.12s "$commit")
mkdir -p "$dir"

if [ "$mode" = merge ]; then
    say "building bdev, which picks the compiler and std tests"
    run_blood "$dir/bdev.log" build --dev bdev.main -o "$dir/bdev"
    [ $rc -eq 0 ] || { tail -n 20 "$dir/bdev.log" >&2; die "bdev did not build: $dir/bdev.log"; }
    # bdev reads the store without updating it, so the store has to hold this commit.
    run_blood "$dir/load.log" load .
    [ $rc -eq 0 ] || { tail -n 20 "$dir/load.log" >&2; die "the checkout has errors: $dir/load.log"; }
fi

# Test files, one per line.
tests_in() { git grep -lE '^test ' -- "$@" | grep '\.blood$' || :; }
if [ "$mode" = full ]; then
    # The folders of the workspace's members, without their /* or /**.
    tests_in $(sed -n '/members:/,/\]/p' workspace.blood | grep -oE '"[^"]+"' | tr -d '"' | sed 's,/\*\**$,,')
else
    "$dir/bdev" ci select-tests --blood "$blood" "$base" HEAD
    git diff --name-only --diff-filter=d "$base...HEAD" -- '*.blood' | while IFS= read -r f; do
        case $f in
            # CI runs some of these in another job, so the selector leaves them out.
            compiler/* | std/*)
                t=${f%.blood}_tests.blood
                [ ! -f "$t" ] || echo "$t"
                ;;
        esac
    done
    # A package runs all its tests when its code changed, and only the changed test files otherwise.
    git diff --name-only "$base...HEAD" -- pkg apps | while IFS= read -r f; do
        case $f in
            *.md) ;;
            *_tests.blood | *_test.blood | *_spec.blood | */tests.blood) [ ! -f "$f" ] || echo "$f" ;;
            *)
                p=$(dirname "$f")
                while [ ! -f "$p/package.blood" ] && [ "$p" != . ]; do p=$(dirname "$p"); done
                [ "$p" = . ] || echo "$p/"
                ;;
        esac
    done | sort -u | while IFS= read -r f; do
        case $f in */) tests_in "$f" ;; *) echo "$f" ;; esac
    done
fi | sort -u > "$dir/files.txt"
[ -s "$dir/files.txt" ] || { say "nothing to test"; exit 0; }

# Parts: one per compiler folder, package or app, cut into pieces.
rm -f "$dir"/*.files
awk -v dir="$dir" -v max="${FORK_TESTS_PART:-80}" '
    {
        n = split($0, p, "/")
        key = p[1]
        if (n > 2 && p[1] != "std") key = p[1] "-" p[2]
        if (seen[key]++ % max == 0) piece[key]++
        print > (dir "/" key sprintf(".%02d", piece[key]) ".files")
    }' "$dir/files.txt"

wait_for_others
say "counting the tests in $(wc -l < "$dir/files.txt" | tr -d ' ') files"
run_blood "$dir/selected.log" test --no-color --list $(cat "$dir/files.txt")
picked=$(total "$dir/selected.log" picked)
[ -n "$picked" ] || { tail -n 20 "$dir/selected.log" >&2; die "blood test --list failed: $dir/selected.log"; }
parts=$(ls "$dir"/*.files | wc -l | tr -d ' ')
say "$picked tests in $parts parts, at $commit; logs in $dir"
if [ $list_only -eq 1 ]; then
    for f in "$dir"/*.files; do printf '%s: %s files\n' "$(basename "$f" .files)" "$(wc -l < "$f" | tr -d ' ')"; done
    exit 0
fi

i=0
ran=0
broken=0
for f in "$dir"/*.files; do
    i=$((i + 1))
    part=$(basename "$f" .files)
    if [ -f "$dir/$part.done" ] && cmp -s "$f" "$dir/$part.ran"; then
        say "$i/$parts $part: already done ($(cat "$dir/$part.done"))"
        ran=$((ran + $(total "$dir/$part.log" picked)))
        continue
    fi
    rm -f "$dir/$part.done"
    wait_for_others
    [ "$(git rev-parse HEAD)" = "$commit" ] || die "the checkout moved to another commit"
    say "$i/$parts $part: $(wc -l < "$f" | tr -d ' ') files"
    start=$(date +%s)
    run_blood "$dir/$part.log" test --no-color --timeout 240 $(cat "$f")
    got=$(total "$dir/$part.log" picked)
    if [ -z "$got" ]; then
        say "$i/$parts $part: no result, exit status $rc; see $dir/$part.log"
        broken=$((broken + 1))
        continue
    fi
    ran=$((ran + got))
    line="$got tests, $(total "$dir/$part.log" failed) failed, $(total "$dir/$part.log" refused) refused, $(($(date +%s) - start)) s"
    cp "$f" "$dir/$part.ran"
    echo "$line" > "$dir/$part.done"
    say "$i/$parts $part: $line"
done

for f in "$dir"/*.files; do
    log=${f%.files}.log
    [ ! -f "$log" ] || failures "$log"
done | sort -u > "$dir/failures.tsv"
[ -f "$known" ] || known=/dev/null
awk -F '\t' -v new="$dir/new-failures.txt" -v old="$dir/known-failures.txt" '
    BEGIN { printf "" > new; printf "" > old }
    NR == FNR {
        if ($0 ~ /^#/ || $1 == "") next
        if ($2 != "refused") names[$1] = 1
        else if (sub(/\*$/, "", $1)) group[$1] = 1
        else refused[$1] = 1
        next
    }
    {
        hit = $1 == "refused" ? $2 in refused : $2 in names
        if ($1 == "refused") for (g in group) if (index($2, g) == 1) hit = 1
        print $2 > (hit ? old : new)
    }' "$known" "$dir/failures.tsv"
say "$ran of $picked tests ran; $(wc -l < "$dir/known-failures.txt" | tr -d ' ') known failures, $(wc -l < "$dir/new-failures.txt" | tr -d ' ') new"
if [ $broken -gt 0 ]; then die "$broken parts gave no result; run the same command again"; fi
if [ -s "$dir/new-failures.txt" ]; then
    cat "$dir/new-failures.txt"
    exit 1
fi
