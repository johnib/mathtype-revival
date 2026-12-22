# MathType Revival

An equation editor for Apple Pages on the Mac, with the classic MathType 6 workflow.

In Pages, press **Cmd+E**. Build the equation with palettes and keyboard shortcuts. Close the
window. The equation goes into the text, on the baseline, as a sharp picture. To change it later,
click it and press Cmd+E again.

> **Status: early preview (0.1.0, pre-release).** Expect rough edges. Read [Limits](#limits)
> before you install.
>
> **License:** source-available, not OSI open source. See [License](#license).

## Requirements

Check these before you install:

| Need | Details |
|---|---|
| Mac | Apple silicon only. Intel Macs are not supported. |
| macOS | macOS 15 (Sequoia) or later. Tested only on macOS 27.3. |
| Pages | Pages must use **English** menus and labels. The app finds Pages controls by their English names, so it does not work when Pages uses another language. The document text can be in any language; right-to-left paragraphs (Hebrew) work. Tested with Pages 16.0 (Creator Studio). See [tested versions](docs/user-guide.md#tested-versions). |
| Font | STIX Two Math. It comes with macOS; you do not need to install it. If it is missing, the app says so and quits: install it again from [stipub/stixfonts](https://github.com/stipub/stixfonts). |
| Permission | Accessibility, once (System Settings > Privacy & Security > Accessibility). The app needs it to paste the equation into Pages. See [Privacy](#privacy). |

The app is not notarized by Apple yet, so macOS blocks it the first time you open it. The
install guide shows how to allow it.

## Install

With Homebrew, or by hand from the zip on the [Releases](../../releases) page. The steps, the first launch and
uninstall are in [docs/install.md](docs/install.md).

By hand:

1. Download `MathTypeRevival-<version>.zip` from [Releases](../../releases) and unzip it.
2. Move `MathTypeRevival.app` to the Applications folder.
3. Open it. macOS blocks it the first time: open System Settings > Privacy & Security and click
   **Open Anyway**.
4. The app lives in the menu bar. It has no Dock icon while it waits.

## Use it

1. In Pages, put the caret where the equation goes.
2. Press **Cmd+E**. The first time, the app asks for the Accessibility permission.
3. Type the equation. Use the palettes or the shortcuts (Cmd+F fraction, Cmd+R square root,
   Cmd+G then a letter for Greek; all in the [user guide](docs/user-guide.md#shortcuts)).
4. Press **Cmd+W** (File > Close and Return to Pages). The equation goes in at the caret.
5. To edit it: click the equation once, press Cmd+E, change it, press Cmd+W.

Also: File > Update (Cmd+S) puts the equation in and keeps the editor open. Edit > Copy as LaTeX
and Copy as MathML put the equation on the clipboard as text. Your clipboard is put back after
each insert.

Full guide: [docs/user-guide.md](docs/user-guide.md).

## Limits

- Pages only. Other apps keep their own Cmd+E. In other apps, use New Equation in the menu bar
  icon, then Edit > Copy and paste.
- English Pages only (see [Requirements](#requirements)).
- Click an equation once and press Cmd+E to edit it. A double-click does not open it.
- The equation stays 12 pt. It does not follow the size of the text around it.
- Not notarized by Apple yet.

All known limits: [user guide, Known limits](docs/user-guide.md#known-limits).

## Privacy

The app sends anonymous usage and error reports, and you can turn this off (see [Telemetry](#telemetry)).
It never sends your equations or your documents. It reads only what it needs from Pages to put the equation in, and it does not log what you type or the text of your documents.
Details: [PRIVACY.md](PRIVACY.md).

## Telemetry

Telemetry is on by default in release builds from 0.2.0. To turn it off, use the notice that the
app shows after the setup, or Preferences > Privacy… at any time. The app sends only closed names
and values: versions, locale codes, a random install ID, counts, times, error codes, the app's own
step names, and the stack frames of a crash or a hang. It never sends equation content, document
names, clipboard data, keys, other apps, paths, or host or user names. `MTRTelemetryDisabled`,
`OTEL_SDK_DISABLED=true` and `DO_NOT_TRACK=1` turn it off too. The `mtr` tool sends nothing. The full
list: [PRIVACY.md](PRIVACY.md#telemetry) and
[docs/telemetry/semantic-layer.md](docs/telemetry/semantic-layer.md).

## Help and contributing

- Questions and bugs: open an issue.
- Security problems: see [SECURITY.md](SECURITY.md). Do not open a public issue.
- Build from source, test and send a change: [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MITNC-1.0](https://github.com/the-shop/mitnc) (MIT + NO CLAUDE License) with one added term.
See [LICENSE](LICENSE).

- Everyone may use, copy, change and share the code on MIT terms, except Anthropic, PBC and its
  affiliates.
- Nobody may use the code to train or improve AI models, or put it in a training dataset.

This is a source-available license. It is not OSI open source, and GitHub does not show it as
MIT. Third-party notices: [NOTICE](NOTICE).

## Not affiliated

This project is not related to WIRIS or Design Science. MathType is a trademark of its owner.
This project uses no code, fonts or artwork from MathType.
