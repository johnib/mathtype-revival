# MathType Revival

Put equations into Apple Pages without LaTeX, with the classic MathType 6 workflow. Press Cmd+E in Pages, build the equation with palettes and keys, and close the window.

![Euler's identity: e to the power of i pi, plus 1, equals 0](docs/images/euler.png)

![A 2 by 2 matrix with a, b, c and d in parentheses, plus a 2 by 3 matrix with 1, 2, 3 over 100, 200, 300 in brackets](Tests/MathExportTests/Golden/m4-matrix.png)
![The integral from 0 to 1 of x dx, plus the contour integral of f over C, plus the double integral of g over D](Tests/MathExportTests/Golden/m4-integrals.png)

_These pictures are real output of the app._

The app is an equation editor in the Mac menu bar. You fill the slots of templates, such as the top and the bottom of a fraction. You do not type LaTeX, which is a text code for math. When you close the editor, the equation goes into your Pages text at the caret (the text cursor). The equation is a PDF picture on the baseline of the text, and it stays sharp at any zoom. To change it later, click it once and press Cmd+E.

MathType 6 for Mac is a 32-bit app, and macOS 10.15 and later do not run 32-bit apps. This app is an independent project.

## At a glance

| Question | Answer |
|---|---|
| Which Mac? | You need a Mac with Apple silicon and macOS 15 (Sequoia) or later. There is no version for Intel Macs. |
| Which apps? | Cmd+E works only in Apple Pages, and Pages must show English menus. The document text can be in any language. For other apps, you copy the equation and paste it. |
| Which permission? | Cmd+E needs the Accessibility permission, because the app copies and pastes in Pages for you. You give it one time. |
| Is it ready? | Version 0.3.2 is an early version. It is tested on screen only with macOS 27.3 and Pages 16.0. |
| Is it notarized? | No. macOS blocks the first open, and you allow the app one time in System Settings. |
| Does it send data? | Yes. Anonymous usage and error reports are on by default, and you can turn them off. See [Telemetry](#telemetry). |
| Cost and license? | The app is free, with no account. The code is source-available, not open source. See [License](#license-and-trademark). |

## Why this app, and when to use a different tool

| Tool | What it does better | Use it when |
|---|---|---|
| Pages: Insert > Equation | It is built in, with no install and no permission. The equation stays a native Pages object. | You know LaTeX or MathML (a different text code for math). |
| MathType for Microsoft 365, by WIRIS | It is a supported product with a paid subscription. Its [macOS page](https://docs.wiris.com/technical-documentation-mathtype-for-microsoft-365/mathtype-compatibility-with-macos) lists Word and PowerPoint, but not Pages. | You write in Word or PowerPoint. |
| [LaTeXiT](https://www.chachatelier.fr/latexit/) | It gives full LaTeX. You can drag its pictures into any app. It needs a LaTeX engine on your Mac. | You already write LaTeX. |
| The Word equation editor | It is built into Word. You can change its equations in Word later. | Your document is in Word. |
| This app | You build equations from templates and keys, with no code. Cmd+E opens an equation again in Pages. | You write in Pages and do not want to type LaTeX. |

Do not use this app if the equation must follow the size of the text around it. Also do not use it if your organization permits only notarized apps or open-source software.

## Install

### With Homebrew

You need [Homebrew](https://brew.sh) 6 or later. You do not need a GitHub account.

```sh
brew install --cask johnib/tap/mathtype-revival
```

The [install guide](docs/install.md) gives more details and the fixes for download errors.

### With a download

1. Open the [latest release](https://github.com/johnib/mathtype-revival/releases/latest).
2. Download `MathTypeRevival-<version>.zip`.
3. This step is optional. Download `SHA256SUMS` to the same folder. In Terminal, go to that folder and run `shasum -a 256 --ignore-missing -c SHA256SUMS`. The output must show `OK` after the name of the zip.
4. Open the zip file.
5. Move `MathTypeRevival.app` to the Applications folder.

## First open

### Step 1: allow the app to open

Gatekeeper is the part of macOS that checks apps from the internet. The app has a self-signed certificate, not an Apple Developer ID. Because of this, Gatekeeper blocks the first open.

1. Open `MathTypeRevival.app` from the Applications folder. macOS refuses to open it.
2. Open System Settings > Privacy & Security.
3. Find the message that the app was blocked. Click **Open Anyway**.
4. Confirm the next question from macOS.

Do not turn Gatekeeper off. It is not necessary. The [install guide](docs/install.md#first-launch-gatekeeper) also gives a Terminal command for this step.

### Step 2: allow the app to work with Pages

A welcome window shows on the first open. Click **Allow Pages…**. System Settings opens, and a small window beside it shows what to click. On macOS 27.3 and later:

1. Click **+** under the list, and choose **MathTypeRevival**. It is under "Recently Requested". If it is in the list already, click ⓘ next to it, and go to step 3.
2. Click the blue button **Choose Apps**.
3. Click **+** in the new window, choose Pages, and click **Open**.
4. Use Touch ID or your password when macOS asks.
5. Next to Pages, change "Ask First" to **Always**. Click **Done**.

Before macOS 27.3, turn on the switch next to MathTypeRevival.

If you click **Later**, the app asks again when you press Cmd+E in Pages.

After this step, a notice tells you that anonymous usage and error reports are on. Click **Keep On** or **Turn Off**.

### Step 3: check that it works

The app has no Dock icon while it waits. It has a square-root icon (√) in the menu bar. In Pages, put the caret in a paragraph and press Cmd+E. The equation window opens.

If the menu bar is full and you cannot see the icon, open the app again from the Applications folder. This opens a new equation. To start the app when you log in, turn on **Launch at Login** in the menu of the icon.

The app uses the STIX Two Math font, which comes with macOS. If the font is missing, the app tells you and quits. Then install the font again from [stipub/stixfonts](https://github.com/stipub/stixfonts).

## Use it

1. In Pages, put the caret where the equation goes.
2. Press **Cmd+E**. The equation window opens.
3. Build the equation. Click templates and symbols in the palettes, or use the keys. Tab moves to the next slot.
4. Press **Cmd+W** (File > Close and Return to Pages).

The equation goes in at the caret, and the caret is after it. The app then puts back the old contents of your clipboard. If Pages has no insertion point in the text, the app tells you and keeps the equation in the editor. Click in the text, then close the editor again.

| To do this | Do these steps |
|---|---|
| Change an equation | Click the equation once in Pages. Press Cmd+E. Change it. Press Cmd+W. |
| Put the equation in and keep the editor open | Choose File > Update (Cmd+S). |
| Remove an equation | Open it with Cmd+E. Press Cmd+A. Press Delete. Press Cmd+W. |
| Use a different app | Choose **New Equation** in the menu of the menu bar icon. Build the equation. Choose Edit > Copy. Paste it in the other app. |
| Get LaTeX or MathML | Choose Edit > Copy as LaTeX or Edit > Copy as MathML. The first picture above copies as `e^{i\pi}+1=0`. |
| Make a native Pages equation | Open the editor with Cmd+E in Pages. Choose File > Insert as Pages Equation (LaTeX). After that, edit the equation with Pages. |

On the test Mac, Close and Return takes about 0.7 seconds. With **Fast Insert (Keep Pages in Front)** on, in the menu of the menu bar icon, it takes about 0.5 seconds.

**Cmd+E has two jobs.** In Pages, it opens the editor. In the editor, it makes a superscript. These are the most common keys in the editor:

| Keys | Result |
|---|---|
| Cmd+F | A fraction |
| Cmd+R | A square root |
| Cmd+E, Cmd+L, Cmd+J | A superscript, a subscript, or both |
| Cmd+9, Cmd+[, Cmd+{ | Parentheses, brackets or braces |
| Cmd+G, then a letter | A Greek letter. For example, Cmd+G and then A gives α. |
| Cmd+K or Shift+Cmd+K, then a key | A symbol, such as ∞, ≤, ≠, ± or ∀ |
| Tab, Shift+Tab | The next slot or the previous slot |

The [shortcut list](docs/user-guide.md#shortcuts) gives all the keys. The [user guide](docs/user-guide.md) tells you about matrices, alignment, styles, sizes, colors, zoom, TeX entry and your own shortcuts.

## Status and limits

Version 0.3.2 is an early version, and the app changes often. The [tested setup](docs/user-guide.md#tested-versions) is macOS 27.3 with Pages 16.0 (Creator Studio) in English, also with Hebrew paragraphs. Arabic is not tested. Other versions can work, but the project did not test them.

These are the most important limits:

- A double-click on an equation does not open it. Click it once, then press Cmd+E.
- The equation does not follow the size of the text around it. It is 12 pt by default.
- In Pages, Cmd+Z takes three steps to remove an equation, and two more for invisible characters.
- Text that you type directly after an equation can be too low. The user guide gives the fix.
- In a right-to-left paragraph, Pages draws a Latin letter that you type directly after an equation over the equation. Hebrew text is correct there.
- The app cannot edit a native Pages equation.

The user guide gives [all the known limits](docs/user-guide.md#known-limits).

## Privacy

The app sends [telemetry](#telemetry) until you turn it off, and the bug reports that you send. It makes no other network connections.

When you press Cmd+E with a selection in Pages, the app copies the selection and looks only for its own equation data. The app logs do not hold your equations, your clipboard, your keys or your document text.

The equation data stays in the PDF picture in your document, so that Cmd+E can open it again. Anyone who gets the document can also read this data.

[PRIVACY.md](PRIVACY.md) gives the details, and it tells you [what the Accessibility permission lets the app do](PRIVACY.md#what-the-accessibility-permission-lets-the-app-do).

## Telemetry

Telemetry is on by default in release builds from 0.2.0. It starts at the first launch. To turn it off, click **Turn Off** in the notice, or choose Privacy… in the menu of the menu bar icon at any time. A build from source sends nothing by default.

The app sends only fixed names and values:

- It sends versions, locale codes, a random install ID, counts, times and error codes.
- It sends the step names of the app, and the stack frames of a crash or a hang.
- It never sends equation content, document names or text, clipboard data, or the keys that you press.
- It never sends the names of other apps, file paths, host names or user names.

The data goes to Honeycomb in the United States, which keeps it for 60 days.

This command also turns telemetry off. Run it before the first open to send nothing at all:

```sh
defaults write dev.barazany.mathtyperevival MTRTelemetryDisabled -bool YES
```

The environment variables `OTEL_SDK_DISABLED=true` and `DO_NOT_TRACK=1` do the same. The `mtr` command-line tool sends nothing. [PRIVACY.md](PRIVACY.md#telemetry) and the [semantic layer](docs/telemetry/semantic-layer.md) give the full list of values.

## Update and uninstall

The app does not check for new versions. To update with Homebrew, run these commands:

```sh
brew update
brew upgrade --cask johnib/tap/mathtype-revival
```

Without Homebrew, download the new zip and replace the app. All releases from 0.2.0 use the same certificate, so macOS keeps your Accessibility permission. If you update from 0.1.0, allow Accessibility one more time. Your settings from 0.1.0 go back to their defaults.

To uninstall with Homebrew, run this command. Add `--zap` to remove the preferences, the caches and the logs too.

```sh
brew uninstall --cask johnib/tap/mathtype-revival
```

Without Homebrew, quit the app from its menu bar icon and move it to the Trash. In both cases, [remove the Accessibility entry](docs/install.md#uninstall) in System Settings.

## Help and feedback

Help > MathType Revival Help shows the user guide in a window, and it works offline.

To report a problem, open an [issue](https://github.com/johnib/mathtype-revival/issues/new/choose). Give your macOS version, your Pages version and the steps. Help > Copy Diagnostics gives you text for the issue, and you can change the text first.

From version 0.3.1, Help > Report a Bug sends your report to the public issue list, without your email. Older versions keep the reports on your Mac, and version 0.3.1 or later sends them.

To report a security problem, read [SECURITY.md](SECURITY.md). Do not open a public issue for it.

## Build from source

You need a Mac with Apple silicon, macOS 15 or later, and Xcode 27 or its command-line tools.

```sh
git clone https://github.com/johnib/mathtype-revival.git
cd mathtype-revival
swift build
swift test
scripts/bundle.sh && open build/MathTypeRevival.app
```

Without a [local certificate](CONTRIBUTING.md#a-stable-signature-for-the-accessibility-permission), you must allow Accessibility again after each build.

The app also contains `mtr`, a command-line tool that draws equation files and converts them to LaTeX or MathML. The cask adds it to your PATH. The [mtr reference](docs/mtr.md) gives the commands.

To send a change, read the [license](#license-and-trademark) and [CONTRIBUTING.md](CONTRIBUTING.md) first. For the design, read the [architecture](docs/architecture.md).

## License and trademark

The license is [MITNC-1.0](https://github.com/the-shop/mitnc) (MIT + NO CLAUDE License), with one added term. The full text is in [LICENSE](LICENSE). This is a source-available license, not an OSI open-source license.

- Everyone may use, copy, change and share the code on MIT terms, except Anthropic, PBC and its affiliates.
- Nobody may use the code to train or improve machine-learning algorithms, or put it in a training dataset.

MathType is a trademark of WIRIS. This project is not connected with, or endorsed by, WIRIS or Design Science. It uses no code, fonts or artwork from MathType. Third-party notices are in [NOTICE](NOTICE).
