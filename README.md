# mathtype-revival

A MathType take for today: a native macOS equation editor for Apple Pages, with the classic MathType 6.x workflow.

Press Cmd+E in Pages. Build the equation with palettes and the keyboard. Close the window. The equation goes inline in the text as a sharp PDF picture. Select it and press Cmd+E to edit it again.

Status: Phase 1 (feasibility test) is done. Phase 2 (editor): linear math with Math auto styles, Edit > Copy as an inline PDF (M1). Phase 3 (Pages flow): Cmd+E, insert on close, File > Update and edit again.

## How to use

1. Open MathTypeRevival.app. It lives in the menu bar.
2. Allow it once in System Settings > Privacy & Security > Accessibility.
3. In Pages, press Cmd+E. Type the equation. Press Cmd+W. The equation goes in at the caret.
4. To change it: click it, press Cmd+E.

Edit > Copy as LaTeX and Copy as MathML put the equation on the clipboard as text. File > Insert
as Pages Equation (LaTeX) makes a native Pages equation instead. Full guide:
[docs/user-guide.md](docs/user-guide.md).

## Build

```
swift build
swift test
scripts/bundle.sh && open build/MathTypeRevival.app
```

The app lives in the menu bar. Choose New Equation to open the editor. If the menu bar is full and
the icon is hidden, open the app again (`open build/MathTypeRevival.app`, Finder, Spotlight or the
Dock) while it runs: that opens a new equation too.

The Debug menu (Insert Test Equation) shows only in debug builds. In a release build (`scripts/bundle.sh`),
turn it on with `defaults write com.example.mathtyperevival MTRShowDebugMenu -bool YES` and open the app again.

## Use with Pages

| Step | What happens |
|---|---|
| Cmd+E in Pages | The editor opens. Other apps keep their own Cmd+E. |
| File > Close and Return to Pages (Cmd+W) | The equation goes inline at the caret, on the baseline; the caret is after it. An empty equation inserts nothing. |
| File > Update (Cmd+S) | The same, and the editor stays open. The next Update or close replaces that picture. |
| Click the equation (or put the caret right after it), Cmd+E | The editor opens that equation. Close and Return replaces the picture. Not one of ours: an empty editor; the insert replaces the selection. |

The app keeps your clipboard: it puts it back after each insert and edit again. Opened from the menu
bar icon, the editor has no document: "Close and Return" copies the equation (paste it anywhere).
Details and test results: [docs/phase3-results.md](docs/phase3-results.md).

## Accessibility permission

The Pages flow types Cmd+C and Cmd+V for you and sets the Baseline Shift field, so the app needs
System Settings > Privacy & Security > Accessibility. If it is off, the app shows an alert with a
button that opens that pane.

macOS keeps the permission for one code signature. `scripts/bundle.sh` signs with the identity
"MathType Revival Local Signing" if your keychain has it (it prints which one it used); otherwise it
signs ad-hoc, and you must allow the app again after every build. To make the local identity once:

1. Make a self-signed certificate and key with `openssl req -x509 -newkey rsa:2048 -nodes -days 3650`,
   subject `CN=MathType Revival Local Signing`, with the extensions `keyUsage=critical,digitalSignature`
   and `extendedKeyUsage=critical,codeSigning`.
2. Pack them into a `.p12` (`openssl pkcs12 -export`) and import it into the login keychain so that
   codesign may use the key: `security import <file>.p12 -k ~/Library/Keychains/login.keychain-db -T /usr/bin/codesign`.
3. Check: `security find-identity -p codesigning` lists "MathType Revival Local Signing". It shows as
   not trusted (`CSSMERR_TP_NOT_TRUSTED`); that is fine for local signing.
4. Delete the key and `.p12` files you made; keep them out of the repository.
5. Run `scripts/bundle.sh`, open the app, and allow it once in Accessibility.

CLI: `swift run mtr render eq.json out.pdf` (or `.png`), `swift run mtr dump in.pdf` (payload JSON and descent),
`swift run mtr latex eq.json` and `swift run mtr mathml eq.json` (also read an equation PDF).

Release package: `scripts/release.sh` builds and signs the app (as `scripts/bundle.sh` does), zips it into
`build/MathTypeRevival-<version>.zip` and prints the SHA-256. It installs nothing.
Homebrew (`brew install --cask`, private tap) and the release steps: [docs/install.md](docs/install.md).

- [User guide](docs/user-guide.md)
- [Specification](docs/spec.md)
- [Phase 1 results](docs/phase1-results.md)
- [Phase 3 results](docs/phase3-results.md)

This project is not related to WIRIS or Design Science. MathType is a trademark of its owner. This project uses no code, fonts or artwork from MathType.

## License

[MITNC-1.0](https://github.com/the-shop/mitnc) (MIT + NO CLAUDE License) with one added term. See [LICENSE](LICENSE).

- Everyone may use, copy, change and share the code on MIT terms, except Anthropic, PBC and its affiliates.
- Nobody may use the code to train or improve AI models, or put it in a training dataset.

This is a source-available license. It is not OSI open source, and GitHub does not show it as MIT.
