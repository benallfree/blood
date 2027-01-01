#!/bin/sh
# tools/fork-diffs.sh: rebuild the branches that show Plasma's changes to Blood, without tests.
#
#   tools/fork-diffs.sh                 rebuild every diff/ branch from HEAD
#   tools/fork-diffs.sh --into NAME     also put the code that no diff has yet into diff/NAME
#   tools/fork-diffs.sh --into NAME PATH...   the same, with only the code under these paths
#
# Run it on main after a change lands and after a new Blood release is merged. Nobody commits to these
# branches by hand. The Blood release is the tag of the version in compiler/ir/version.blood.
#
#   diff/all     the Blood release and one commit with all our changes
#   diff/NAME    the Blood release and one change. A change listed below with another change as its
#                base starts from that one, so its compare page is diff/BASE...diff/NAME
#
# A new change gets a line in `diffs` below, and then `--into NAME` fills it. When a change to HEAD
# belongs to an existing diff, `--into` adds it there and moves the diffs above it. Run it once with
# paths for each diff when a new Blood release changed code that several diffs change.
# The script fails if the separate diffs don't add up to diff/all, file for file. It also puts the
# release's commit in the README's compare links. Then push:
#
#   git push --force origin 'refs/heads/diff/*'
#
# Exit status: 0 done, 1 the diffs don't add up, 2 it could not run.
set -eu
LC_ALL=C
export LC_ALL

# NAME BASE; `release` is the Blood release.
diffs='
bsqlite-subqueries  release
bsqlite-errors      bsqlite-subqueries
bsqlite-recursive   bsqlite-errors
bsqlite-joins       bsqlite-recursive
bsqlite-triggers    bsqlite-joins
bsqlite-writes      bsqlite-triggers
bsqlite-fts5        bsqlite-writes
bsqlite-limits      bsqlite-fts5
bsqlite-crash-check bsqlite-limits
embed               release
dispatch            release
targets             release
plasma              release
'

die() { printf 'fork-diffs: %s\n' "$*" >&2; exit 2; }
into=
case $# in
    0) ;;
    1) die "usage: $0 [--into NAME [PATH...]]" ;;
    *) [ "$1" = --into ] || die "usage: $0 [--into NAME [PATH...]]"; into=$2; shift 2 ;;
esac
cd "$(git rev-parse --show-toplevel)"
names=$(printf '%s' "$diffs" | awk 'NF { print $1 }')
if [ -n "$into" ]; then
    printf '%s\n' "$names" | grep -Fxq -- "$into" || die "no diff named $into; add it to the list in this script"
fi

number() { sed -n "s/^pub const BLOOD_VERSION_$1: .* = \([0-9]*\).*/\1/p" compiler/ir/version.blood; }
version=$(number MAJOR).$(number MINOR).$(number PATCH)
release=$(git rev-parse -q --verify "refs/tags/v$version^{commit}") || die "no tag v$version; run git fetch upstream --tags"
head=$(git rev-parse HEAD)
git merge-base --is-ancestor "$release" "$head" || die "HEAD does not contain v$version"

GIT_INDEX_FILE=$(mktemp -d)/index
export GIT_INDEX_FILE
trap 'rm -rf "$(dirname "$GIT_INDEX_FILE")"' EXIT

# Print the tree of the release with the differences from $1 to $2 applied, leaving tests out.
code_tree() {
    git read-tree "$release"
    git diff --binary --full-index "$1" "$2" -- . ':!*_tests.blood' ':!*_test.blood' ':!*_test.sh' \
        ':!pkg/bsqlite/compat/test_abi.c' ':!tools/install/test_installer_windows.ps1' > "$GIT_INDEX_FILE.patch"
    [ ! -s "$GIT_INDEX_FILE.patch" ] || git apply --cached "$GIT_INDEX_FILE.patch"
    git write-tree
}

# Print the tree of $2 with the change from $1 to $3. Where the two overlap, $2 stays; the check at
# the end then finds what is missing.
apply_change() {
    # Status 1 means that one side deleted a file the other changed. The tree on the first line then has the file.
    rc=0
    merged=$(git merge-tree --write-tree -X ours --no-messages --merge-base="$1" "$2" "$3") || rc=$?
    [ $rc -le 1 ] || die "cannot carry the change $1..$3 over to $2"
    printf '%s\n' "$merged" | head -n 1
}

# Make branch $1 a commit of tree $2 on $3, with message $4, unless it is that already.
set_branch() {
    old=$(git rev-parse -q --verify "refs/heads/$1" || :)
    if [ -n "$old" ] && [ "$(git rev-parse "$old^{tree}")" = "$2" ] && [ "$(git rev-parse "$old^")" = "$3" ] &&
        [ "$(git log -1 --format=%B "$old")" = "$4" ]; then
        return 0
    fi
    git update-ref "refs/heads/$1" "$(printf '%s\n' "$4" | git commit-tree "$2" -p "$3")"
}

note='Made by tools/fork-diffs.sh, which replaces it. Tests are on main.'
all=$(code_tree "$release" "$head")
set_branch diff/all "$all" "$release" "Plasma's changes to Blood $version

$note"

# Rebuild each diff on its base. $1 and $2, when given, are a change to add to the diff $into.
build() {
    while read -r name base; do
        [ -n "$name" ] || continue
        if [ "$base" = release ]; then on=$release; else on=$(git rev-parse "refs/heads/diff/$base"); fi
        if old=$(git rev-parse -q --verify "refs/heads/diff/$name"); then
            tree=$(apply_change "$old^" "$on" "$old")
        else
            tree=$(git rev-parse "$on^{tree}")
        fi
        if [ $# -eq 2 ] && [ "$name" = "$into" ]; then tree=$(apply_change "$1" "$tree" "$2"); fi
        set_branch "diff/$name" "$tree" "$on" "$name: Plasma's change to Blood $version

$note"
    done <<LIST
$diffs
LIST
}

# Print the tree of the release with every diff applied.
sum() {
    tree=$(git rev-parse "$release^{tree}")
    for name in $names; do tree=$(apply_change "refs/heads/diff/$name^" "$tree" "refs/heads/diff/$name"); done
    echo "$tree"
}

build
total=$(sum)
if [ -n "$into" ] && [ "$total" != "$all" ]; then
    # The paths that are left in "$@" limit what goes in.
    wanted=$all
    if [ $# -gt 0 ]; then
        git read-tree "$total"
        git diff --binary --full-index "$total" "$all" -- "$@" > "$GIT_INDEX_FILE.patch"
        [ -s "$GIT_INDEX_FILE.patch" ] || die "nothing is missing under $*"
        git apply --cached --whitespace=nowarn "$GIT_INDEX_FILE.patch"
        wanted=$(git write-tree)
    fi
    build "$total" "$wanted"
    total=$(sum)
fi

for name in $names all; do
    printf '%-22s%s\n' "$name" "$(git diff --shortstat "diff/$name^" "diff/$name")"
done
if [ "$total" != "$all" ]; then
    git diff --stat "$total" "$all"
    printf 'fork-diffs: the diffs do not add up to diff/all; the difference is above. Run --into NAME [PATH...]\n' >&2
    exit 1
fi
echo "the diffs add up to diff/all, on Blood $version ($release)"

if grep -Eq 'compare/[0-9a-f]{40}\.\.\.diff/' README.md; then
    sed -E "s#compare/[0-9a-f]{40}\.\.\.diff/#compare/$release...diff/#g" README.md > "$GIT_INDEX_FILE.readme"
    if ! cmp -s "$GIT_INDEX_FILE.readme" README.md; then
        cat "$GIT_INDEX_FILE.readme" > README.md
        echo "README.md now links to $release; commit it and run this again with --into plasma"
    fi
fi
