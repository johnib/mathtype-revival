# Contributing

Thank you for helping. This file says how to build the app, how to test it, and how to send a
change.

Please read the [LICENSE](LICENSE) (MITNC-1.0) first. It is a source-available license, not an
open source license: it has terms about who may use the code and about AI training. A contribution
is made under the same license.

## Set up

You need:

- A Mac with Apple silicon.
- macOS 15 or later. The project is developed and tested on macOS 27.3.
- Xcode 27 (the project uses Swift 6 and is tested with Xcode 27.3, Swift 6.4). The command line
  tools of that Xcode are enough to build and test; you do not need to open Xcode.
- Apple Pages, to try the Cmd+E flow by hand.

```sh
git clone https://github.com/johnib/mathtype-revival.git
cd mathtype-revival
swift build
swift test
```

## Run the app

```sh
scripts/bundle.sh && open build/MathTypeRevival.app
```

`scripts/bundle.sh` makes a release build in `build/MathTypeRevival.app` and signs it. The app
lives in the menu bar: choose New Equation to open the editor. If the menu bar is full and the
icon is hidden, open the app again while it runs (Finder, Spotlight or `open`): that opens a new
equation too.

The Debug menu (Insert Test Equation) shows only in debug builds (#283). In the release build that
`scripts/bundle.sh` makes, turn it on with
`defaults write dev.barazany.mathtyperevival MTRShowDebugMenu -bool YES` and open the app again.

### A stable signature for the Accessibility permission

The Pages flow needs System Settings > Privacy & Security > Accessibility. macOS keeps that
permission for one code signature. `scripts/bundle.sh` signs with the identity
"MathType Revival Local Signing" if your keychain has it (it prints which one it used).
Otherwise it signs ad hoc, and you must allow the app again after every build.

To make the local identity once:

1. Make a self-signed certificate and key with `openssl req -x509 -newkey rsa:2048 -nodes -days 3650`,
   subject `CN=MathType Revival Local Signing`, with the extensions `keyUsage=critical,digitalSignature`
   and `extendedKeyUsage=critical,codeSigning`.
2. Pack them into a `.p12` (`openssl pkcs12 -export`) and import it into the login keychain so
   that codesign may use the key:
   `security import <file>.p12 -k ~/Library/Keychains/login.keychain-db -T /usr/bin/codesign`.
3. Check: `security find-identity -p codesigning` lists "MathType Revival Local Signing". It shows
   as not trusted (`CSSMERR_TP_NOT_TRUSTED`); that is fine for local signing.
4. Delete the key and the `.p12` file. Never commit them (`.gitignore` blocks the common key and
   certificate file types).
5. Run `scripts/bundle.sh`, open the app, and allow it once in Accessibility.

### The command-line tool

```sh
swift run mtr render eq.json out.pdf    # or out.png
swift run mtr dump in.pdf               # the equation data and the descent of an equation PDF
swift run mtr latex eq.json             # also reads an equation PDF
swift run mtr mathml eq.json            # also reads an equation PDF
swift run mtr --version                 # the version; the release app has mtr in Contents/MacOS
```

The commands and exit codes: [docs/mtr.md](docs/mtr.md) (also `man mtr` after the cask install).

## Documents for contributors

- [docs/architecture.md](docs/architecture.md): the modules and how an equation goes to Pages and back.
- [docs/payload-format.md](docs/payload-format.md): the equation data inside the PDF.
- [docs/testing.md](docs/testing.md): the test targets, environment variables and golden images.
- [docs/spec.md](docs/spec.md) and [docs/reference/mathtype6-mac-ui.md](docs/reference/mathtype6-mac-ui.md):
  the MathType 6 behavior that the app copies.
- [docs/releasing.md](docs/releasing.md): how a release is made (maintainers).
- [docs/archive/](docs/archive): old plans and test results.

## Report a bug or ask for a feature

Open an issue with the bug or feature form. For a bug, give the macOS version, the Pages version
and the app version, and the steps. Do not paste the text of private documents.

Issues are the only public channel: this project does not use GitHub Discussions. For a question,
use the feature form.

Security problems: do not open a public issue. See [SECURITY.md](SECURITY.md).

## Send a change

1. For anything larger than a small fix, open an issue first, so we can agree on the approach.
2. Make a branch from `main`.
3. Keep the change small and on one subject.
4. A bug fix comes with a test that fails without the fix and passes with it.
5. Run `swift build` and `swift test`. All tests must pass. If golden PNGs change, say why in
   the PR (see [docs/testing.md](docs/testing.md)).
6. If you change what the user sees, update [docs/user-guide.md](docs/user-guide.md). Also add
   one line under `## [Unreleased]` in [CHANGELOG.md](CHANGELOG.md).
7. A new source file needs the SPDX license line: run `scripts/spdx-headers.sh` after `git add`.
   `LicenseRef-MITNC-1.0` stands for the full text of [LICENSE](LICENSE), with its added term.
8. Open a pull request and fill in the template. CI runs the build and the tests.

### Commit messages

Start the subject with a type, and name the issue in the body:

```
fix: keep the caret after the equation when Pages is slow

Closes #123
```

| Type | For |
|---|---|
| `feat:` | A new feature. |
| `fix:` | A bug fix. |
| `docs:` | Documents only. |
| `test:` | Tests only. |
| `chore:` | Build, scripts and repository upkeep. |
| `ci:` | The CI workflow. |

### Sign off your commits (DCO)

Each commit must have a `Signed-off-by` line. It says that you wrote the change, or have the
right to send it, under the project's license, as the
[Developer Certificate of Origin 1.1](https://developercertificate.org/) describes. Add it with:

```sh
git commit -s
```

## Code of conduct

Everyone in this project follows the [Code of Conduct](CODE_OF_CONDUCT.md).
