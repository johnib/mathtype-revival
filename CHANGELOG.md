# Changelog

All notable changes to this project are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).
The version is set in one place: `Sources/MathCore/Version.swift`.

## [Unreleased]

### Added

- `mtr` ships inside the app (`Contents/MacOS/mtr`), and the cask puts it on the PATH.
- `mtr --version`, `mtr help`, and `mtr <command> -h`.
- `mtr` man page and bash and zsh completions, linked by the cask; reference in `docs/mtr.md`.
- Release builds keep the dSYM of each shipped binary (`<App>-<version>.dSYM.zip`), and
  `scripts/symbolicate.sh` reads crash and hang frames with it.
- TeX language entry from the keyboard, and TeX paste.
- Format > Color on characters and templates, and Format > Color > Edit Color Menu.
- Align At = / . / Top / Center / Bottom, and matrix row alignment.
- Matrix: equal column widths, equal row heights, and partition lines.
- Nudge, Reset Nudge, Line Spacing, Fence Alignment, and Inline Equation.
- Preferences: Customize Keyboard, Functions Recognized, Cut and Copy, Workspace
  Preferences (ruler units, spaces color, toolbar size), preference files and recent files.
- Define Styles Simple mode, and a Help button on the Define dialogs.
- View > Show All and Show Nesting.

### Changed

- `CFBundleVersion` is a build number that only goes up (the commit count), not the version.
- `scripts/release.sh` stops when the tag does not agree with the version, writes `SHA256SUMS`,
  and signs, notarizes and staples when a Developer ID is set.
- The cask downloads the zip from the public GitHub release: an install needs no GitHub login
  or token. `brew livecheck` finds new versions.
- A `v*` tag starts the release workflow, which publishes the release and updates the tap.

### Fixed

- Cmd+E in Pages: the key hold, the open, the Update and Insert as Pages Equation are more
  reliable when Pages is slow, loses the front, or is relaunched.
- Status bar shows one Color area; alerts carry the app icon; dialog controls fit.

## [0.1.0] - 2026-12-21

First pre-release, for the Homebrew cask. Signed with a local certificate, not notarized.

[Unreleased]: https://github.com/johnib/mathtype-revival/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/johnib/mathtype-revival/releases/tag/v0.1.0
