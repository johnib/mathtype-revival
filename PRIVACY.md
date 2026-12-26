# Privacy

Short version: the app sends anonymous usage and error reports, crashes included, and you can turn
this off at any time. It never sends your equations, your documents, your clipboard or the keys that
you press. It also sends a bug report when you write and send one with Help > Report a Bug. It
keeps your settings on your Mac. It does not log what you type or the text of your documents.

This file describes the current version. If a later version collects any data, this file will
say what, before that version is released.

## What the app sends

The bug reports that you send, and [telemetry](#telemetry) until you turn it off. The app makes no
other network connections. It opens something outside only when you click, and only this:

| Where you click | What opens |
|---|---|
| "Continue" in the permission alert, "Allow Pages…" in the welcome | The Accessibility pane of System Settings, and the question of macOS for the permission |
| "Show what is sent" and "Privacy policy" in the telemetry notice, "Privacy policy" in the Privacy dialog | A page of this project on GitHub, in your browser |
| A link in the Help window. In a build without the guide, also Help itself | That page, in your browser |

If a second copy of the app starts, it opens the copy that runs, and quits.

### Bug reports

Help > Report a Bug opens a form. Nothing is sent until you press Send. A report holds:

| What | Notes |
|---|---|
| What you wrote | Your home folder shows as `~`; the user name, host name and key-like text are taken out. |
| Your email, if you give one | Only so the developers can reply. It is not made public, and it is kept at most 180 days. |
| The diagnostics shown in the form | The same text as Copy Diagnostics: versions, states and the app's last log lines, with the same redaction, but without the telemetry install ID. It has the random ID of this launch, so that the developers can find the telemetry of that launch. You can change it in the form. No equation, document, clipboard or settings content. |
| A random install ID | Made on your first report. Used only to limit how many reports one copy of the app can send; it is not made public. |

The app sends the report over HTTPS to a small relay service run by the developers, which files it
in the project's public bug list (without the email and install ID). The relay keeps no copy of the report (only the email, as above) and
writes no request logs. If the relay cannot be reached, the report waits in
`~/Library/Application Support/dev.barazany.mathtyperevival/Reports/` (at most 20 reports) and is sent
at the next launch or within 30 minutes; delete that folder to cancel them. A report that is not accepted then stays there,
and is not sent again, until you send or cancel it in the form. If the app cannot write there, it keeps nothing and tells you. The relay code is in
[relay/](relay/).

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
| Sees your key presses | While the editor has the keyboard, while the app types into Pages, while the editor opens, until you let go of a Cmd+W that closed the editor, and, for Cmd+E, while Pages is the front app. macOS gives the app each key press then, also one for another app. The app looks for Cmd+E, Cmd+S and Cmd+W and lets all other keys pass. It keeps none, except in the case below. |
| Holds back your key presses for a moment | While the app types into Pages (about 2 seconds, longer when Pages is busy), and from Cmd+E until the editor window opens, the keys you press for Pages or the editor are kept in memory and then typed again in order (into the editor, or into Pages after the equation), so they do not mix with the app's keys. When there is no safe place for them, for example after an insert that stopped, they are dropped with a beep. Shortcuts can be dropped too. They are not stored or logged. |
| Sees that you press a mouse button, and where | Only while the app types into Pages or waits for it to finish. macOS tells the app each press, and the app compares its place with the windows on the screen (their owner and frame, not their title or content), to know whether you clicked in Pages. It keeps only a count. It also asks macOS whether a mouse button is down. |

The app does not read the text of your documents. When you press Cmd+E while something is
selected in Pages, the app copies the selection and looks only for its own equation data in it;
it does not keep or log the rest. The Cmd+E shortcut is active only while Pages is the front app;
in other apps the key goes to them unchanged.

## The clipboard

To put an equation into Pages, and to read an equation back for editing, the app uses the
clipboard. Before it does, it keeps a copy of what was on the clipboard, in memory, and puts it
back afterwards. When Pages is blocked, your clipboard comes back later: only when Pages has handled
the paste, or quits. Until then the equation is on the clipboard. If you copy something in that time,
your new copy stays. If you quit the app in that time, it waits for Pages for 5 seconds, then it puts your
clipboard back.

Other programs can read the clipboard. The app marks the equation that it puts there for an insert as
temporary, so that a clipboard manager can ignore it, and tells macOS to keep it on this Mac: Universal
Clipboard does not bring it to your other devices. What you had on the clipboard comes back as it was,
with the marks that it had. When the app looks at the selection in Pages, Pages itself writes the
copy, and the app cannot mark it. The app puts your clipboard back as soon as it has read that copy, in
some milliseconds. In that time a clipboard manager can still record it, and Universal Clipboard can bring
it to your other devices.

## What the app keeps on your Mac

| What | Where |
|---|---|
| Settings: styles, sizes, spacing, key shortcuts, the Color menu, toolbar and view options, and the paths of the last 4 preference files you saved or loaded | The app's preferences file in `~/Library/Preferences` (macOS user defaults) |
| Preference files you save with Preferences > Save to File | Where you choose |
| Bug reports that wait for a connection, and the random install ID | `~/Library/Application Support/dev.barazany.mathtyperevival/Reports/`; the ID in the preferences file |
| A diagnostics record of the app's recent runs: status lines, flow steps, times, outcomes and error codes (the same closed text as the log; 1 MB, at most two files) | `~/Library/Logs/MathType Revival/diagnostics.jsonl` |
| Crash and hang reports that macOS (MetricKit) gives the app, the last 20 | `~/Library/Application Support/dev.barazany.mathtyperevival/Diagnostics/metrickit/` |
| The date of the first launch (for the install age range below) | The preferences file |
| Your choice in the telemetry notice: on or off, its date, and the version of the notice | The preferences file |
| Telemetry waiting to be sent, while telemetry is on (1 MB at most; each event is deleted after 7 days, or at once when you turn telemetry off or reset the ID) | `~/Library/Application Support/dev.barazany.mathtyperevival/telemetry/` |
| The last version launched, the last day the app was used (UTC), and which error codes were reported on which day (at most 100) | The preferences file |

These files stay on your Mac. Telemetry, while it is on, sends the values in the list below, some of
them from these records (for example the install ID and the numbers and stack frames of a crash). Help > Copy Diagnostics shows the diagnostics text
before you copy it anywhere.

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

## Telemetry

**Telemetry is on by default in release builds from 0.2.0.** The app sends anonymous usage and
error reports from its first launch. The welcome window says so, and a notice shows after the
Accessibility setup: "Anonymous usage and error reports are on", with two buttons of equal size,
Keep On and Turn Off. Closing the notice changes nothing.

If you turn telemetry off, the app sends nothing more, not even your choice. A later version never
turns it on again. If a later version adds a new kind of data, the notice shows again to those who
share. A build without a key (a fork, or your own build) sends nothing, unless you give it your own collector
(see "Turning it off").

Preferences > Privacy… (also in the menu of the app's menu bar icon) changes your choice at any
time, resets the install ID, and shows the data sent: the last 100 requests exactly as they went,
and what waits to be sent. Turning it off deletes what waits at once. When something else keeps
telemetry off (see below), the dialog says what.

### What it sends

Only names and values from a closed list in the code. Each value is a number, a yes/no, an app
or Pages version, one of the app's own fixed words (for example `commit` or `no_copy_answer`), or
stack frames of the app's own binary (an image ID and an offset, no names or paths). The full
list, with every allowed value, is in
[docs/telemetry/semantic-layer.md](docs/telemetry/semantic-layer.md); tests keep it equal to the
code.

| Event | What it is | Sent by this version |
|---|---|---|
| `mtr.app.install` | The first launch (no version stored before). | yes |
| `mtr.app.update` | The first launch of a new version. | yes |
| `mtr.app.launch` | A launch. | yes |
| `mtr.app.active_day` | The first use on a UTC day (at launch, at activation, and hourly while the app runs). | yes |
| `mtr.app.second_instance` | A second copy of the app handed over to this one. | not yet |
| `mtr.permission.ax` | The Accessibility permission: its state at launch, the alert, Open System Settings, granted later. | yes |
| `mtr.hotkey.register_failed` | Cmd+E could not be set up (another app holds it). | yes |
| `mtr.keyhold.tap_unavailable` | The keyboard event tap could not be made. | yes |
| `mtr.editor.closed` | An editor window closed: its outcome, open time, feature counts, and how fast it answered. | yes |
| `mtr.export.copied` | Edit > Copy or Copy as LaTeX / MathML. | yes |
| `mtr.prefs.changed` | A counted preference changed (fast insert, the View toggles, zoom, the preference dialogs). | yes |
| `mtr.error` | An error outside a flow, once per code and source per UTC day. | yes |
| `mtr.crash` | A crash from MetricKit. | yes |
| `mtr.hang` | A hang from MetricKit. | yes |
| `mtr.stall` | The main thread did not answer for more than 1 s. | yes |
| `mtr.daily_metrics` | One day's MetricKit metrics. | yes |
| `mtr.telemetry.dropped` | Events the exporter dropped because its memory was full. | yes |
| `mtr.telemetry.enabled` | You turned telemetry on again in Preferences > Privacy… (a no sends nothing). | yes |

How fast the editor answers is a summary for each window: the usual and the slowest time from a key, a click or a
pick to its picture, and the number of short freezes. It never says which key, which item or where.

The flows (open, Close and Return, Update, remove, Insert as Pages Equation) are also sent as
traces: their step names, times, outcomes and error codes.

Each event and trace also carries: the app version, build number, git commit and channel, the
macOS version, the
processor type, the model of the Mac (for example "Mac14,2", no serial number), the language and region codes of your locale, a random ID new at each launch
(and with each new install ID), a random install ID, and how long ago the app was first launched as a range (for example
"1-7 days"), never the date.

### What it never collects

Equation content, document names or text, clipboard data, keystrokes, other apps (it records
only whether the front app was Pages, this app, or another app), file paths, host names, user
names, and hardware IDs. Error messages are never sent: an error is sent as its code.

### The install ID

A random ID, made on this Mac, not derived from the hardware. Preferences > Privacy… has a
"Reset ID" button; turning telemetry off and on also makes a new one. Both also delete the events that
wait to be sent, and change the random ID of this launch. So nothing that is sent has an ID
that joins the old install ID and the new one. The other values, such as the app version and the region, stay the
same. (Bug reports use a separate random ID, described above.)

### Where it goes

To Honeycomb (honeycomb.io), in the United States, which keeps events for 60 days. Honeycomb
receives the IP address of the connection, as any server does; the app does not send it as a
field.

### Turning it off

Any one of these keeps telemetry off:

- Turn Off in the notice, or Preferences > Privacy… at any time.
- `defaults write dev.barazany.mathtyperevival MTRTelemetryDisabled -bool YES` (also from an MDM
  profile).
- The environment variable `OTEL_SDK_DISABLED=true`.
- The environment variable `DO_NOT_TRACK=1`.

`OTEL_EXPORTER_OTLP_ENDPOINT`, with `OTEL_EXPORTER_OTLP_HEADERS`, sends the data to your own
OpenTelemetry collector instead (until you turn telemetry off); the app's own key goes only to its
default endpoint. An app opened from the Finder or the Dock does not get variables from your shell
profile: set them with `launchctl setenv NAME value` and open the app again.

### The command-line tool

`mtr` sends nothing. It does not contain the telemetry code (a test checks this).

## Remove the app and its data

Delete the app, its preferences file, `~/Library/Logs/MathType Revival/` and
`~/Library/Application Support/dev.barazany.mathtyperevival/`. With Homebrew,
`brew uninstall --cask --zap mathtype-revival` removes all of them. Then remove the app from System Settings >
Privacy & Security > Accessibility.

## Questions

Open an issue. For a security problem, see [SECURITY.md](SECURITY.md).
