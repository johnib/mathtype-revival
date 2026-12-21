# Privacy

Short version: the app sends nothing anywhere. It has no network code, no analytics and no
crash reporting. It keeps your settings on your Mac. It does not log what you type or the text
of your documents.

This file describes the current version. If a later version collects any data, this file will
say what, before that version is released.

## What the app sends

Nothing. The app makes no network connections. The only outside thing it opens is the Accessibility pane
of System Settings, when you click "Open System Settings" in its permission alert.

## What the Accessibility permission lets the app do

macOS asks you to allow the app in System Settings > Privacy & Security > Accessibility. With
that permission an app can read the windows of other apps and send key presses to them. This app
uses it only with Pages, only for these steps:

| What | Why |
|---|---|
| Sends key presses to Pages (Cmd+C, Cmd+V, arrow keys, Delete) | To copy the selected equation, paste the new one and put the caret after it. |
| Reads Pages menus and sets the Baseline Shift field | To put the equation on the text baseline. |
| Opens Insert > Equation in Pages and fills it in | Only when you choose File > Insert as Pages Equation. |
| Reads the title of the front Pages window | To show the document name in the editor's title. |
| Holds back your key presses for a moment | While the app types into Pages (about 2 seconds), and from Cmd+E until the editor window opens, the keys you press are kept in memory and then typed again in order (into the editor, or into Pages after the equation), so they do not mix with the app's keys. They are not stored or logged. |

The app does not read the text of your documents. When you press Cmd+E while something is
selected in Pages, the app copies the selection and looks only for its own equation data in it;
it does not keep or log the rest. The Cmd+E shortcut is active only while Pages is the front app;
in other apps the key goes to them unchanged.

## The clipboard

To put an equation into Pages, and to read an equation back for editing, the app uses the
clipboard. Before it does, it keeps a copy of what was on the clipboard, in memory, and puts it
back afterwards.

## What the app keeps on your Mac

| What | Where |
|---|---|
| Settings: styles, sizes, spacing, key shortcuts, the Color menu, toolbar and view options, and the paths of the last 4 preference files you saved or loaded | The app's preferences file in `~/Library/Preferences` (macOS user defaults) |
| Preference files you save with Preferences > Save to File | Where you choose |

The app does not keep a copy of your equations. Each equation is stored only in your Pages
document, inside the equation picture (see below).

## The equation inside the picture

Each equation picture that the app puts into Pages holds the equation as data (so that you can
edit it again). Anyone who has the document can read that data, just as they can see the
picture. The format is in [docs/payload-format.md](docs/payload-format.md).

## Logs

The app writes short status messages to the macOS unified log: the steps of an insert, times
and counts. A test (`Tests/PagesBridgeTests/LogPrivacyTests.swift`) checks that no log message
contains clipboard text, typed keys, document text or names, or the equation.

## Remove the app and its data

Delete the app and its preferences file. With Homebrew,
`brew uninstall --cask --zap mathtype-revival` does both. Then remove the app from System Settings >
Privacy & Security > Accessibility.

## Questions

Open an issue. For a security problem, see [SECURITY.md](SECURITY.md).
