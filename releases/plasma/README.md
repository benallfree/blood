# Release this fork

The version is `X.Y.Z-plasma.N`: the Blood release in `main`, then `BLOOD_VERSION_BUILD` from
[`compiler/ir/version.blood`](../../compiler/ir/version.blood). `N` starts at 1 for each Blood release.

1. Set `BLOOD_VERSION_BUILD` and write `releases/plasma/v<version>.md` on `main`.
2. Run **Actions → Release this fork** on `main` with `publish` off. It builds and checks the macOS, Linux and Windows
   archives.
3. Run it again with `publish` on. It tags `main` and creates the GitHub release.
4. Commit the release's `stable.json` to `releases/channel/blood/cli/` on `main`. `blood update` reads it there.
5. Commit the release's `blood-plasma.rb` to `Formula/` in
   [benallfree/homebrew-tap](https://github.com/benallfree/homebrew-tap).

`tools/build-macos-compiler-release.sh` builds the macOS archive on any Mac with Apple silicon.
