# Install with Homebrew

MathType Revival installs as a Homebrew cask from the private tap `johnib/homebrew-tap`.
Needs: Apple silicon, macOS 15 (Sequoia) or later, Homebrew 6 or later, and read access to
`johnib/mathtype-revival` and `johnib/homebrew-tap` on GitHub.

## Install

```sh
gh auth login                       # once; the cask downloads the zip with this login
brew tap johnib/tap git@github.com:johnib/homebrew-tap.git
brew install --cask johnib/tap/mathtype-revival
```

- `brew tap` clones the private tap over SSH (your GitHub SSH key). `brew tap johnib/tap` without the
  URL uses HTTPS and needs a Git credential helper for github.com.
- The full name `johnib/tap/mathtype-revival` trusts this one cask (Homebrew 6+ tap trust). To use
  the short name later: `brew trust --cask johnib/tap/mathtype-revival`.
- The app goes to `/Applications/MathTypeRevival.app`.

### How the download authenticates

The repository is private, so the release zip is not at a public URL. The cask downloads it from
the GitHub API asset endpoint (`api.github.com/repos/johnib/mathtype-revival/releases/assets/<id>`)
with an `Authorization` header. The token is, in order:

1. `HOMEBREW_GITHUB_API_TOKEN`, if set (a fine-grained token with read access to the repository's
   contents is enough);
2. else the GitHub CLI login (`gh auth token`), found by Homebrew.

The token is read each time the cask loads, so a short-lived `gh` token is fine. It is not stored
in the tap or the Caskroom, but `brew info --json --cask mathtype-revival` prints the evaluated
header: do not share that output.

## First launch: Gatekeeper

The app is signed with a local certificate ("MathType Revival Local Signing"), not a Developer ID,
and it is not notarized. Homebrew keeps the download's quarantine flag, so Gatekeeper checks the app
on first open and blocks it ("Apple could not verify ..."). Allow this one app:

1. Open `/Applications/MathTypeRevival.app` once; macOS refuses it.
2. System Settings > Privacy & Security > "MathType Revival was blocked ..." > **Open Anyway**, then
   confirm.

Or, from Terminal, for this app only: `xattr -d com.apple.quarantine /Applications/MathTypeRevival.app`.

Do not turn Gatekeeper off (`spctl --master-disable`); it is not needed.
`brew upgrade` keeps your approval when the new version is signed with the same certificate
(Homebrew 7 checks the signature before it carries the approval over).

## Accessibility (once)

Cmd+E in Pages needs Accessibility. Press Cmd+E in Pages; if the permission is off, the app shows an
alert: click "Open System Settings" and turn on **MathType Revival** in Privacy & Security >
Accessibility. macOS ties the permission to the signature, so it stays across upgrades signed with
the same certificate. Details: [user guide](user-guide.md#accessibility-permission-once).

## Uninstall

```sh
brew uninstall --cask mathtype-revival          # quits the app, removes it from /Applications
brew uninstall --cask --zap mathtype-revival    # also removes its preferences and caches
brew untap johnib/tap
```

`--zap` removes `~/Library/Preferences/com.example.mathtyperevival.plist` and the app's caches.
The Accessibility entry stays in System Settings; remove it there (the minus button) or with
`tccutil reset Accessibility com.example.mathtyperevival`.

## Troubleshooting

- `Error: No such file or directory @ rb_file_s_rename ... .zip.incomplete` (or HTTP 401/404):
  the download had no valid token. Run `gh auth status`, or set `HOMEBREW_GITHUB_API_TOKEN`.
- `Refusing to load cask ... from untrusted tap`: use the full name
  `johnib/tap/mathtype-revival`, or `brew trust --cask johnib/tap/mathtype-revival`.

## Releasing a new version

1. Set `version` in `Sources/MathCore/Version.swift` (the only place), move the
   `[Unreleased]` notes in `CHANGELOG.md` under the new version; commit.
2. `scripts/release.sh v<version>` (stops when the tag does not agree with the version; builds
   the app with `mtr` inside, signs, checks that `mtr --version` agrees, zips to
   `build/MathTypeRevival-<version>.zip` and writes `build/SHA256SUMS`).
3. `gh release create v<version> --prerelease --target <commit> build/MathTypeRevival-<version>.zip build/SHA256SUMS`

### Public release (after the Developer ID, #272)

`scripts/release.sh` signs with the hardened runtime, notarizes and staples when
`DEVELOPER_ID` (the "Developer ID Application: ..." identity) and `NOTARY_PROFILE` (a
`xcrun notarytool store-credentials` profile) are set. With `RELEASE_PUBLIC=1` it stops
unless both are set, so an ad-hoc or locally signed build cannot go out by mistake:

```sh
RELEASE_PUBLIC=1 DEVELOPER_ID="Developer ID Application: <name> (<team>)" \
  NOTARY_PROFILE=<profile> scripts/release.sh v<version>
```

Then publish without `--prerelease`, so the cask's `livecheck` finds it. Not done yet:
a release workflow on `v*` tags that runs this with the secrets in a protected environment,
and updates the tap (#275).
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
