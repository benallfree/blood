# Release Plasma

The version is `X.Y.Z-plasma.N`: the Blood release in `main`, then `BLOOD_VERSION_BUILD` from
[`compiler/ir/version.blood`](../../compiler/ir/version.blood). `N` starts at 1 for each Blood release.

For a new Blood release, first merge its tag into `main` on a branch, change the release named in the README, and run
`tools/fork-tests.sh full`. Merge the branch, run `tools/fork-diffs.sh`, commit the README if the script changed it, and
push `main` and the `diff/` branches. Before merging any other change into `main`, run
`tools/fork-tests.sh merge origin/main` and then `tools/fork-diffs.sh`.

To release:

1. Set `BLOOD_VERSION_BUILD` and write `releases/plasma/v<version>.md` on `main`.
2. Run **Actions → Release Plasma** on `main` with `publish` off. It builds and checks the macOS, Linux and Windows
   archives.
3. Run it again with `publish` on. It tags `main` and creates the GitHub release.
4. Commit the release's `stable.json` to `releases/channel/plasma/cli/` on `main`. `plasma update` reads it there.
5. Commit the release's `plasma.rb` to `Formula/` in [bloodhq/homebrew-tap](https://github.com/bloodhq/homebrew-tap),
   and its `plasma.json` to `bucket/` in [bloodhq/scoop-bucket](https://github.com/bloodhq/scoop-bucket).

`tools/build-macos-compiler-release.sh` builds the macOS archive on any Mac with Apple silicon.
