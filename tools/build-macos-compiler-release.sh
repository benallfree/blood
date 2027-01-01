#!/bin/sh
# tools/build-macos-compiler-release.sh <seed-blood-bin> <new-work-dir> <out-dir>: build, sign,
# package and check this fork's macOS arm64 release archive from this checkout.
#
# It follows the `macos` job of .github/workflows/compiler-release.yml: a profile-guided ThinLTO
# build of blood.drive.main, a std-store sealed by the finished binary, plasma-dev (Blood's blood-dev), the staged docs,
# then `plasma-dev release-check` and a run of the unpacked archive. The build uses about 10 GB
# of memory. <new-work-dir> must not exist yet; the script leaves it in place, logs included.
#
# Environment:
#   BLOOD_JOBS           compiler jobs (default: 2)
#   BLOOD_RELEASE_PGO    1 (default) or 0 to skip the profile-guided passes
#   BLOOD_PREV_SIGS_DIR  previous API signatures from tools/stage-compiler-share.sh --fetch-prev
set -eu
LC_ALL=C
COPYFILE_DISABLE=1
export LC_ALL COPYFILE_DISABLE
umask 022

die() { printf 'build-macos-compiler-release: %s\n' "$*" >&2; exit 1; }
# macOS 27's codesign leaves bytes of a longer old signature after the new one, and release-check
# refuses them, so the old signature goes first.
sign() { codesign --remove-signature "$1" && codesign --force --sign - --timestamp=none "$1" && codesign --verify --strict "$1"; }
step() { printf '== %s %s\n' "$(date +%T)" "$*"; }

[ $# -eq 3 ] || die "usage: $0 <seed-blood-bin> <new-work-dir> <out-dir>"
[ "$(uname -sm)" = "Darwin arm64" ] || die "needs macOS on Apple silicon"
root=$(CDPATH='' cd "$(dirname "$0")/.." && pwd)
[ -x "$1" ] || die "the seed compiler is not executable: $1"
seed=$(CDPATH='' cd "$(dirname "$1")" && pwd)/$(basename "$1")
mkdir "$2" || die "the work directory must be new: $2"
work=$(CDPATH='' cd "$2" && pwd)
mkdir -p "$3"
out=$(CDPATH='' cd "$3" && pwd)
pgo=${BLOOD_RELEASE_PGO:-1}
BLOOD_JOBS=${BLOOD_JOBS:-2}
BLOOD_THREADS=${BLOOD_THREADS:-$BLOOD_JOBS}
BLOOD_TOOLCHAIN=local
export BLOOD_JOBS BLOOD_THREADS BLOOD_TOOLCHAIN
unset BLOOD_LTO BLOOD_NO_LTO BLOOD_PGO_GENERATE BLOOD_PGO_USE LLVM_PROFILE_FILE

part() { sed -n "s/^pub const BLOOD_VERSION_$1: u16 = \([0-9][0-9]*\)u16\$/\1/p" "$root/compiler/ir/version.blood"; }
# The Blood release this fork build contains; the shipped docs and migrations are named after it.
release="$(part MAJOR).$(part MINOR).$(part PATCH)"
version="$release-plasma.$(part BUILD)"

ws=$work/ws
stage=$work/stage
mkdir -p "$stage" "$work/profraw" "$work/bdev/pkg" "$work/bdev/apps"

step "staging the compiler sources for plasma $version"
(cd "$root" && sh tools/stage-bootstrap-ws.sh "$ws")
cd "$ws"
if [ "$pgo" = 1 ]; then
    step "building the instrumented compiler"
    BLOOD_STD_STORE=0 BLOOD_LTO=thin BLOOD_PGO_GENERATE="$work/profraw" "$seed" --db "$work/db" build blood.drive.main -o "$work/gen"
    codesign --force --sign - --timestamp=none "$work/gen"
    step "recording the profile"
    BLOOD_STD_STORE=0 BLOOD_CALLS=off BLOOD_CACHE_DIR="$work/train" LLVM_PROFILE_FILE="$work/profraw/blood-%p-%m.profraw" "$work/gen" check .
    xcrun llvm-profdata merge -o "$work/blood.profdata" "$work"/profraw/*.profraw
    [ -s "$work/blood.profdata" ] || die "no profile was recorded"
    BLOOD_PGO_USE=$work/blood.profdata
    export BLOOD_PGO_USE
fi
step "building the release compiler"
BLOOD_STD_STORE=0 BLOOD_LTO=thin "$seed" --db "$work/db" build blood.drive.main -o "$stage/plasma"
unset BLOOD_PGO_USE
otool -l "$stage/plasma" > "$work/blood.otool"
if grep -q __llvm_prf_ "$work/blood.otool"; then die "the release compiler still has profiling code"; fi
strip -x "$stage/plasma"
sign "$stage/plasma"
got=$("$stage/plasma" --version | head -n 1)
case $got in
    "plasma $version "*) ;;
    *) die "the compiler reports '$got', expected plasma $version" ;;
esac

step "sealing the standard library"
BLOOD_STD_STORE=0 "$stage/plasma" build --std-store "$stage/std-store"
[ -s "$stage/std-store/sysroot.k2" ] || die "the std-store has no sysroot.k2"

step "building plasma-dev"
cp -R "$root/std" "$work/bdev/std"
cp -R "$root/pkg/binfmt" "$root/pkg/tar" "$work/bdev/pkg/"
cp -R "$root/apps/bdev" "$work/bdev/apps/bdev"
printf 'Workspace { members: ["std", "pkg/binfmt", "pkg/tar", "apps/bdev"] }\n' > "$work/bdev/workspace.blood"
cd "$work/bdev"
BLOOD_STD_STORE=0 BLOOD_CACHE_DIR="$work/bdev-db" "$stage/plasma" build bdev.main -o "$stage/plasma-dev"
strip -x "$stage/plasma-dev"
sign "$stage/plasma-dev"
chmod 0755 "$stage/plasma" "$stage/plasma-dev"

step "packaging"
cd "$root"
cp LICENSE UNICODE-LICENSE.txt THIRD-PARTY-NOTICES.md "$stage/"
set -- --stage --root "$root" --version "$release" --bdev "$stage/plasma-dev" \
    --share-out "$stage/share" --readme-out "$stage/README.md"
if [ -n "${BLOOD_PREV_SIGS_DIR:-}" ]; then set -- "$@" --prev-dir "$BLOOD_PREV_SIGS_DIR"; fi
sh tools/stage-compiler-share.sh "$@"
(. .github/release/lib.sh && check_release_metadata_parity --allow-older-seed --root . --staged-skill "$stage/share/skill/SKILL.md")
archive=plasma-$version-macos-arm64.tar.gz
tar --format=pax --owner=0 --group=0 --numeric-owner --no-xattrs -czf "$out/$archive" \
    -C "$stage" plasma plasma-dev std-store share LICENSE README.md THIRD-PARTY-NOTICES.md UNICODE-LICENSE.txt
"$stage/plasma-dev" release-check --strict --name plasma --target macos-arm64 "$out/$archive"

step "running the unpacked archive"
mkdir "$work/unpack" "$work/home"
tar -xzf "$out/$archive" -C "$work/unpack"
cd "$work/unpack"
HOME=$work/home
export HOME
codesign --verify --strict ./plasma
codesign --verify --strict ./plasma-dev
./plasma-dev --version
sh "$root/tools/check-packaged-std.sh" "$PWD/plasma"
sh "$root/tools/smoke-real-pkg.sh" "$PWD/plasma" "$root/pkg/toml"
./plasma new hello
cd hello
../plasma test
../plasma build hello.main -o hello
[ "$(./hello)" = "hello from hello" ] || die "the hello program printed something else"
step "done: $out/$archive"
