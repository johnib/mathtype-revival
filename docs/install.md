# Install with Homebrew

MathType Revival installs as a Homebrew cask from the public tap `johnib/homebrew-tap`.
Needs: Apple silicon, macOS 15 (Sequoia) or later, and Homebrew 6 or later. You do not need a
GitHub account or a token. The layout needs the STIX Two Math font, which comes with macOS
(`/System/Library/Fonts/Supplemental/STIXTwoMath.otf`); if it is missing, the app says so and
quits: install it again from https://github.com/stipub/stixfonts.

## Install

```sh
brew install --cask johnib/tap/mathtype-revival
```

- This command adds the tap `johnib/tap` and installs the cask. The zip comes from the public
  GitHub release (`https://github.com/johnib/mathtype-revival/releases`).
- The full name `johnib/tap/mathtype-revival` trusts this one cask (Homebrew 6+ tap trust). To use
  the short name later: `brew trust --cask johnib/tap/mathtype-revival`.
- The app goes to `/Applications/MathTypeRevival.app`.

## Update

```sh
brew update
brew upgrade --cask mathtype-revival
```

`brew update` gets the new cask from the tap. Homebrew also does this by itself, at most once
in 24 hours, before `brew upgrade`. `brew outdated --cask` shows if a new version is available.

## First launch: Gatekeeper

The app is signed with a local certificate ("MathType Revival Local Signing"), not a Developer ID,
and it is not notarized. A notarized release (after #272) opens with no warning, and the release
notes say so. Until then, Homebrew keeps the download's quarantine flag, so Gatekeeper checks the app
on first open and blocks it ("Apple could not verify ..."). Allow this one app:

1. Open `/Applications/MathTypeRevival.app` once; macOS refuses it.
2. System Settings > Privacy & Security > "MathType Revival was blocked ..." > **Open Anyway**, then
   confirm.

Or, from Terminal, for this app only: `xattr -d com.apple.quarantine /Applications/MathTypeRevival.app`.

Do not turn Gatekeeper off (`spctl --master-disable`); it is not needed.
You do this once. `brew upgrade` keeps your approval when the new version is signed with the same
certificate: Homebrew 6.0.10 and later compare the signature of the new app with the old one
before they keep the approval. A new certificate, or an ad-hoc signature, needs a new approval.
The release notes say when a version needs a new approval.

## Accessibility (once)

Cmd+E in Pages needs Accessibility. Press Cmd+E in Pages; if the permission is off, the app shows an
alert: click "Open System Settings" and turn on **MathType Revival** in Privacy & Security >
Accessibility. macOS ties the permission to the signature, so it stays across upgrades signed with
the same certificate. Details: [user guide](user-guide.md#accessibility-permission-once).

## Uninstall

```sh
brew uninstall --cask mathtype-revival          # quits the app, removes it from /Applications
brew uninstall --cask --zap mathtype-revival    # also removes its preferences, caches and logs
brew untap johnib/tap
```

`--zap` removes `~/Library/Preferences/dev.barazany.mathtyperevival.plist`, the app's caches and its local diagnostics log (`~/Library/Logs/MathType Revival`, which never leaves your Mac).
The Accessibility entry stays in System Settings; remove it there (the minus button) or with
`tccutil reset Accessibility dev.barazany.mathtyperevival`.

## Troubleshooting

- HTTP 404 on the download: the tap is older than the release. Run `brew update`, then try again.
- `Refusing to load cask ... from untrusted tap`: use the full name
  `johnib/tap/mathtype-revival`, or `brew trust --cask johnib/tap/mathtype-revival`.

Maintainers: the release steps are in [releasing.md](releasing.md).
