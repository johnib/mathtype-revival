# Releasing (maintainers)

How a new version gets to Homebrew users. User install steps: [install.md](install.md).

## Make a release

1. Set `version` in `Sources/MathCore/Version.swift` (the only place), move the
   `[Unreleased]` notes in `CHANGELOG.md` under the new version; commit.
2. `scripts/release.sh` (builds the app with `mtr` inside, signs, checks that `mtr --version`
   agrees, zips to `build/MathTypeRevival-<version>.zip` + `.sha256`).
3. `gh release create v<version> --prerelease --target <commit> build/MathTypeRevival-<version>.zip build/MathTypeRevival-<version>.zip.sha256`
4. `scripts/cask.sh v<version>`: writes `version`, `sha256` and `asset_id` into
   `Casks/mathtype-revival.rb` from the uploaded asset. Commit it.
5. Copy `Casks/mathtype-revival.rb` to `Casks/` in `johnib/homebrew-tap`, commit, push.
   Then `brew update && brew upgrade --cask mathtype-revival`.

## When the repository becomes public

The token is then not needed. In the cask, drop `asset_id`, `token` and `headers`, and use the
release download URL:

```ruby
url "https://github.com/johnib/mathtype-revival/releases/download/v#{version}/MathTypeRevival-#{version}.zip"
```

Make `johnib/homebrew-tap` public too, and `brew tap johnib/tap` works without the URL. The app is
still not notarized, so the Gatekeeper step stays until it is signed with a Developer ID and
notarized (the official `homebrew/cask` repository accepts only notarized apps).
