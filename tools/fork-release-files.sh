#!/bin/sh
# tools/fork-release-files.sh <SHA256SUMS.txt> <out-dir>: write the files that point users at a
# Plasma release, from the checksums of its archives:
#
#   plasma.rb    the Homebrew formula, for Formula/ in bloodhq/homebrew-tap
#   plasma.json  the Scoop manifest for Windows, for bucket/ in bloodhq/scoop-bucket
#   stable.json  what `plasma update` reads, for releases/channel/plasma/cli/ on `main`
set -eu
LC_ALL=C
export LC_ALL

die() { printf 'fork-release-files: %s\n' "$*" >&2; exit 1; }
[ $# -eq 2 ] || die "usage: $0 <SHA256SUMS.txt> <out-dir>"
sums=$1
out=$2
repo=bloodhq/plasma

version=$(sed -n 's/^[0-9a-f]\{64\} [ *]plasma-\([0-9.]*-plasma\.[0-9]*\)-macos-arm64\.tar\.gz$/\1/p' "$sums")
[ -n "$version" ] || die "$sums lists no macOS archive of a Plasma release"
sha() {
    got=$(awk -v name="plasma-$version-$1" '{ f = $2; sub(/^\*/, "", f) } f == name { print $1 }' "$sums")
    printf '%s\n' "$got" | grep -Eq '^[0-9a-f]{64}$' || die "$sums needs exactly one checksum for plasma-$version-$1"
    printf '%s\n' "$got"
}
mac=$(sha macos-arm64.tar.gz)
linux=$(sha linux-x86_64.tar.gz)
linux_arm=$(sha linux-arm64.tar.gz)
windows=$(sha windows-x86_64.zip)
base="https://github.com/$repo/releases/download/v$version"
mkdir -p "$out"

cat > "$out/plasma.rb" <<EOF
class Plasma < Formula
  desc "Fork of the Blood programming language"
  homepage "https://github.com/$repo"
  version "$version"
  license "MIT"

  on_macos do
    depends_on arch: :arm64
    depends_on macos: :sequoia

    on_arm do
      url "$base/plasma-$version-macos-arm64.tar.gz"
      sha256 "$mac"
    end
  end

  on_linux do
    on_intel do
      url "$base/plasma-$version-linux-x86_64.tar.gz"
      sha256 "$linux"
    end

    on_arm do
      url "$base/plasma-$version-linux-arm64.tar.gz"
      sha256 "$linux_arm"
    end
  end

  # The compiler finds std-store/ and share/ next to its own file, so they stay together.
  def install
    libexec.install Dir["*"]
    bin.install_symlink libexec/"plasma", libexec/"plasma-dev"
  end

  def caveats
    <<~TEXT
      Building programs needs Clang 16 or newer.
      The command is plasma. It doesn't replace an installed blood.
    TEXT
  end

  test do
    assert_match "plasma #{version} ", shell_output("#{bin}/plasma --version")
    system bin/"plasma", "new", "hello"
    cd "hello" do
      system bin/"plasma", "test"
    end
  end
end
EOF

# Scoop unpacks the zip itself, so the manifest restores the library's proof file times from the
# archive's .blood-proof-mtimes, as install.ps1 does. Without them the compiler checks std again.
{
    cat <<EOF
{
    "version": "$version",
    "description": "Fork of the Blood programming language",
    "homepage": "https://github.com/$repo",
    "license": "MIT",
    "notes": "Building programs needs Clang 16 or newer, lld-link, the MSVC C++ build tools and the Windows SDK.",
    "architecture": {
        "64bit": {
            "url": "$base/plasma-$version-windows-x86_64.zip",
            "hash": "$windows"
        }
    },
EOF
    cat <<'EOF'
    "pre_install": [
        "$root = (Get-Item -LiteralPath $dir).FullName",
        "$times = [IO.File]::ReadAllBytes(\"$root\\.blood-proof-mtimes\")",
        "$proofs = [string[]]@(Get-ChildItem \"$root\\share\\blood\\std-store\\k2-std\\*\\proofs\" -Recurse -File -Force | ForEach-Object { $_.FullName.Substring($root.Length + 1).Replace('\\', '/') })",
        "[Array]::Sort($proofs, [StringComparer]::Ordinal)",
        "if ($times.Length -ne 8 * $proofs.Count) { throw 'The archive has the wrong number of proof file times.' }",
        "for ($i = 0; $i -lt $proofs.Count; $i++) { [IO.File]::SetLastWriteTimeUtc(\"$root\\$($proofs[$i])\", [DateTime]::new([BitConverter]::ToInt64($times, 8 * $i), [DateTimeKind]::Utc)) }"
    ],
    "bin": [
        "bin\\plasma.exe",
        "bin\\plasma-dev.exe"
    ]
}
EOF
} > "$out/plasma.json"

cat > "$out/stable.json" <<EOF
{
  "release": {
    "version": "$version",
    "notes_url": "https://github.com/$repo/releases/tag/v$version",
    "targets": {
      "macos-arm64": { "sha256": "$mac" },
      "linux-x64": { "sha256": "$linux" },
      "linux-arm64": { "sha256": "$linux_arm" },
      "windows-x64": { "sha256": "$windows" }
    }
  }
}
EOF
printf 'wrote plasma.rb, plasma.json and stable.json to %s for plasma %s\n' "$out" "$version"
