# Testing

```sh
swift build
swift test
```

`swift test` runs every test target: `MathCoreTests`, `MathLayoutTests`, `MathExportTests`,
`EditorUITests`, `PropertyTests` and `PagesBridgeTests`. The tests use Swift Testing (`@Test`).
CI runs the same two commands (`.github/workflows/ci.yml`).

Run one part:

```sh
swift test --filter MathCoreTests
swift test --filter Golden
```

## Where to run them

- The editor and Pages tests use AppKit: they make windows, menus and pasteboards. Run them in a
  logged-in macOS user session (a desktop session or a macOS CI runner), not in a session without
  a window server.
- They do not put windows on the screen. Each editor test uses an off-screen presenter and fails
  if a window of the test process is visible when it ends (`NoVisibleWindows.swift`).
- Each test has settings of its own (`testDefaults`, `ownSettings`). No test reads or writes those of the user, or leaves
  a file in `~/Library/Preferences` (`noTestLeavesSettingsOnTheMac`).
- They do not touch your keyboard, your hot keys or your clipboard, so you can use the Mac while
  they run. The app turns the real ones on at launch (`LiveSystem.turnOn`); in a test run they are
  off, and there is nothing to set up. A test that needs a keyboard gives its own `FakeInput`. A
  test that copies or pastes makes its own named pasteboard. `RealSystemSafetyTests` checks this.
- A Pages test that makes hundreds of commits has the trait `.manyCommits`: its pasteboards are in memory. Else it
  holds the main thread, and the other tests wait behind it.
- A Pages test does not measure real time: its suite has the trait `.noRealTime`, and the waits of the app go by a
  clock of the test (`LateClock`). What a test lets happen later goes on that clock too: `FreeTime.clock.after`, not
  `Task.sleep`. Other tests can hold the main thread for more than 30 s on CI. To see what that does, set
  `MTR_BUSY_MAIN=1` (see below).
- They do not need Pages or the Accessibility permission. Pages is replaced by fakes, except in
  the one manual test below, which also turns the real keyboard and clipboard on.

## Environment variables

| Variable | Used by | What it does |
|---|---|---|
| `RECORD=1` | `GoldenTests` | Writes new golden PNGs instead of comparing. |
| `PROPERTY_SEEDS=<n>` | `PropertyTests` | Number of seeds per property. Default 500 (the same seeds in every run). Set a larger number for a longer hunt. |
| `PROPERTY_SEED=<n>` | `PropertyTests` | Editor property: run only seed n. |
| `PROPERTY_TRACE=1` | `PropertyTests` | Editor property: print each seed (to find the seed of a crash). |
| `PROPERTY_TRACE_OPS=1` | `PropertyTests` | Editor property: print each edit and the state before it. |
| `MATH_RENDER_DIR=<dir>` | `MathTableRenderTests` | Where the stretchy-glyph sheets go. Default: the temporary folder. |
| `MTR_BUSY_MAIN=1` | `PagesBridgeTests` | Makes the main thread as busy as on a slow CI runner: held for 30 s, then 40 times for 2 s. Off by default. Takes about 2 minutes more. |
| `MTR_LIVE_PAGES=1` | `LivePagesFallbackTests` | Turns on a manual test against the real Pages (see below). Off by default and in CI. |
| `MTR_LIVE_PAGES_OUT=<file>` | `LivePagesFallbackTests` | Where that test writes its results (TSV). |

## Golden images

`Tests/MathExportTests/Golden/<name>.png` are pictures of the sample equations
(`Tests/MathExportTests/Samples.swift`), drawn at 4x. The test allows small antialiasing
differences: at most 0.5% of the pixels may differ by more than 64 in a channel.

The pictures come from the fonts of macOS (STIX Two Math, Times, Symbol). A new macOS version can
change a font and so a picture. When a golden test fails:

1. Look at what changed. A moved or missing part is a bug; a font change is not.
2. If the new pictures are right, record them: `RECORD=1 swift test --filter Golden`.
3. Look at each new PNG before you commit it, and say in the PR which macOS version made them.

## Property tests

`PropertyTests` make random equations from fixed seeds (`Generators.swift`) and check that the
model, the layout and every export hold for them (for example: export, read back, same equation).
A failure prints its seed and the equation (or the list of edits), so it can be run again. A
crash ends the test process: find its seed with `PROPERTY_TRACE=1`. Failures that have an open
issue are listed in `KnownIssues.swift`. The header of `PropertyCheck.swift` has the details.

## The manual Pages test

`LivePagesFallbackTests` puts one equation per palette into Pages through File > Insert as Pages
Equation, with real key presses. It needs Pages in front with the caret in an empty document, and
the Accessibility permission for the test runner. It types into the front app, so do not use the
Mac while it runs.

```sh
MTR_LIVE_PAGES=1 MTR_LIVE_PAGES_OUT=/tmp/live.tsv swift test --filter LivePagesFallbackTests
```

## Before you open a PR

- `swift build` and `swift test` pass, with no failed test.
- A bug fix has a test that fails without the fix and passes with it.
- Changed golden PNGs are explained in the PR.
