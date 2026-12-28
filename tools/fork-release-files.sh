#!/bin/sh
# tools/fork-release-files.sh <SHA256SUMS.txt> <out-dir>: write the two files that point users at a
# fork release, from the checksums of its archives:
#
#   blood-plasma.rb  the Homebrew formula, for Formula/ in benallfree/homebrew-tap
#   stable.json      what `blood update` reads, for releases/channel/blood/cli/ on `main`
set -eu
LC_ALL=C
export LC_ALL

die() { printf 'fork-release-files: %s\n' "$*" >&2; exit 1; }
[ $# -eq 2 ] || die "usage: $0 <SHA256SUMS.txt> <out-dir>"
sums=$1
out=$2
repo=benallfree/blood

version=$(sed -n 's/^[0-9a-f]\{64\} [ *]blood-\([0-9.]*-plasma\.[0-9]*\)-macos-arm64\.tar\.gz$/\1/p' "$sums")
[ -n "$version" ] || die "$sums lists no macOS archive of a fork release"
sha() {
    got=$(awk -v name="blood-$version-$1" '{ f = $2; sub(/^\*/, "", f) } f == name { print $1 }' "$sums")
    printf '%s\n' "$got" | grep -Eq '^[0-9a-f]{64}$' || die "$sums needs exactly one checksum for blood-$version-$1"
    printf '%s\n' "$got"
}
mac=$(sha macos-arm64.tar.gz)
linux=$(sha linux-x86_64.tar.gz)
windows=$(sha windows-x86_64.zip)
base="https://github.com/$repo/releases/download/v$version"
mkdir -p "$out"

cat > "$out/blood-plasma.rb" <<EOF
class BloodPlasma < Formula
  desc "Ben Allfree's fork of the Blood programming language"
  homepage "https://github.com/$repo"
  version "$version"
  license "MIT"

  on_macos do
    depends_on arch: :arm64
    depends_on macos: :sequoia

    on_arm do
      url "$base/blood-$version-macos-arm64.tar.gz"
      sha256 "$mac"
    end
  end

  on_linux do
    depends_on arch: :x86_64

    on_intel do
      url "$base/blood-$version-linux-x86_64.tar.gz"
      sha256 "$linux"
    end
  end

  # The compiler finds std-store/ and share/ next to its own file, so they stay together.
  def install
    libexec.install Dir["*"]
    bin.install_symlink libexec/"blood", libexec/"blood-dev"
  end

  def caveats
    <<~TEXT
      Building programs needs Clang 16 or newer.
      If you also have Blood in ~/.blood/bin, the one that comes first in PATH runs.
    TEXT
  end

  test do
    assert_match "blood #{version} ", shell_output("#{bin}/blood --version")
    system bin/"blood", "new", "hello"
    cd "hello" do
      system bin/"blood", "test"
    end
  end
end
EOF

cat > "$out/stable.json" <<EOF
{
  "release": {
    "version": "$version",
    "notes_url": "https://github.com/$repo/releases/tag/v$version",
    "targets": {
      "macos-arm64": { "sha256": "$mac" },
      "linux-x64": { "sha256": "$linux" },
      "windows-x64": { "sha256": "$windows" }
    }
  }
}
EOF
printf 'wrote %s and %s for blood %s\n' "$out/blood-plasma.rb" "$out/stable.json" "$version"
