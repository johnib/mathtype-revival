# Changelog

All notable changes to this project are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).
The version is set in one place: `Sources/MathCore/Version.swift`.

## [Unreleased]

## [0.3.7] - 2026-12-27

### Changed

- An equation goes into Pages 16.0 with one paste, at its height at once. In the same test on one Mac this takes
  0.2 s and not 0.55 s (#682).
- Cmd+Z in Pages takes two steps to undo an insert in Pages 16.0. It was five.

## [0.3.6] - 2026-12-26

### Fixed

- The insertion point in Pages stays at its place while an equation goes in. It does not go to the start of the line for
  a moment (#677).
- A change of an equation in Pages plays no alert sound and shows no highlight (#676).

### Changed

- A change of an equation that you clicked takes 0.85 s and not 1.05 s, and a new equation takes 0.55 s and not 0.6 s, in
  the same test on one Mac.
- Cmd+Z in Pages takes five steps to undo an insert. It was four.

## [0.3.5] - 2026-12-26

This version was not released. Version 0.3.6 has its changes.

### Fixed

- A new equation goes into Pages with no flicker. The text before it does not show a selection for a moment, and the
  equation does not jump down to the baseline: it is at the correct height from the start (#673).
- Pages does not play the alert sound at each new equation any more.

### Changed

- A new equation goes in about 25% faster: 0.7 s and not 0.9 s in the same test on one Mac.

## [0.3.4] - 2026-12-26

### Changed

- The usage reports say how fast the editor answers: the time from a key, a pick, a click or a dialog to its picture, the
  short freezes, and the waits before an open and an insert. They never say which key or which
  item. This is a new kind of data, so the notice about the reports shows one more time.

## [0.3.3] - 2026-12-26

### Fixed

- On macOS 27.3 the app can have the permission for other apps, but not for Pages. Then each insert failed, and the
  message said that you used the mouse. The app now asks macOS about Pages itself, says so at Cmd+E, before you type an
  equation, and shows step by step what to click in System Settings (#665).
- A click after a long wait for Pages is not given as the reason any more.

### Changed

- The usage and error reports say why Pages gave no answer: the permission for Pages, the step and the macOS error of a
  read, how many failed and how long they took. They also have the model of the Mac, for example "Mac14,2".

## [0.3.2] - 2026-12-26

### Fixed

- A photo that you copied on your iPhone stays on the clipboard. An insert removed it. The app now stops before that, and
  says what to do (MTR-309). A text from the iPhone works as before.

## [0.3.1] - 2026-12-23

### Fixed

- Help > Report a Bug sends your report. Reports that an older version kept on your Mac go out at the next launch.

## [0.3.0] - 2026-12-23

### Highlights

- An equation in the editor is not lost any more. Quit, a log out and a shut down ask first when it is not in a
  document, and Cmd+E in Pages brings a minimized or hidden editor back with its equation.
- An equation in an empty line keeps the font, the size and the style of the line.
- An equation goes into Pages faster: about 0.7 s on the test Mac, and about 0.5 s with Fast Insert on.
- Inserts and shortcuts work with a Hebrew, a Dvorak and other keyboard layouts on, and an equation stands correctly next to
  a Hebrew word.
- In a table cell, double-click an equation and press Cmd+E to change it.
- The ' key types a real prime: f′(x). A curly ’ in pasted text is a prime too.
- With TeX entry on (Preferences > Workspace Preferences), TeX that you type or paste can have functions, matrices,
  colors, `\binom`, `aligned`, `\mathcal`, `\begin{equation}` around it, and much more.
- You can select a part of the equation with the mouse and copy only that part.
- The dialogs take a decimal comma, say what is wrong with a value, and Undo takes back what they changed.
- VoiceOver reads the equation as words, and the name of each field in the dialogs.

### Known limits

- A Latin letter typed directly after an equation in a right-to-left paragraph: Pages draws the two on top of each other.
  Put a space between them.
- A copy of an equation that you clicked in Pages floats on the page and is not in the text. Select the equation with
  Shift and an arrow key (press it two times), then copy and paste (#621).
- Help > Report a Bug still keeps your report on your Mac in this release. A later release sends the kept reports.

### Added

- TeX that you type or paste can have `\cfrac`, `\mathcal`, `\bmod`, `\pmod`, `\label`, and `\begin{equation}` around it.
- The menu of the menu bar icon shows the version, and also the commit for a build that is not a release. Click the line
  to copy it. About and Copy Diagnostics show the same text.
- About shows the owner of the MathType trademark, and that this project is not connected with it.

### Changed

- The equation goes into Pages faster: the app waits for what Pages shows, with no fixed pause after each key. A change
  of an equation takes about 0.2 s more than a new one. A change of a clicked equation took about 2 s with Fast Insert
  on, and a change of an equation that is alone in the document took more than 3 s.

### Fixed

- With Fast Insert on, Cmd+M and Cmd+H in the editor work. Both put the editor into the Dock.
- An equation directly after a Hebrew or Arabic word in a left-to-right line is next to the word. Pages drew it over the
  word. The app now puts a space of about 0.2 pt between them. It looks for such a word only when a right-to-left keyboard
  is turned on. For an equation that is there already, type a space before it.
- Cmd+E in Pages, New Equation and a click on the Dock icon bring a minimized or hidden editor back with its equation.
  A new, empty editor opened and the equation was lost.
- Quit, a log out and a shut down do not throw the equation in the editor away: when it is not in a document, the app
  asks, and Cancel keeps the editor open. An insert into Pages that runs comes to its end first.
- Cmd+E in Pages with an editor from New Equation open: the close puts its equation into Pages and keeps your
  clipboard. It put the equation on the clipboard, with no message. The title of such an editor does not name the Pages
  document in front any more.
- An open TeX entry is not lost. A close, an Update, a copy, a pick from the toolbar or a menu, and a click in the
  equation put it in first, where you typed it. If it is not complete or has an unknown command, it stays open and the
  status bar says why. Paste and Undo work on the TeX entry, not on the equation behind it.
- An equation in an empty line keeps the paragraph style, font, size and color of the line, also for the text after
  it. Pages changed the line to "Default", Helvetica 12. The same for an equation that you edit alone in its line.
- An insert in a list item sets the equation on the baseline. It stopped with MTR-401.
- In a table cell, Cmd+E after a double-click on an equation opens that equation. It opened an empty editor, and the
  close put a second equation beside the old one.
- After the message that the old equation is not selected (MTR-303), a click on that equation and a close replace it.
  An edit of an equation directly before another one, selected as text, does not stop with that message any more.
- The messages about an insert say what the next close really does, and which dialog Pages shows. Without an insertion
  point, the editor says so at once at Cmd+E, not only at the close. For a selected table cell, two selected equations
  or one that floats on the page, the message says how to go on.
- When another app or a shortcut of macOS has Cmd+E, the app says so (MTR-102) at the second press in Pages. The message
  never came.
- Cmd+E in Pages, and New Equation, close the welcome before the editor opens. The editor could open behind it and take
  no keys. Cancel in the alert for the Accessibility permission goes back to Pages.
- An insert works with a Hebrew, Arabic, Russian or Greek keyboard layout on, as fast as with a Latin one. It took 9 s
  and stopped with MTR-403, and the equation stayed selected in Pages.
- An insert works with a Dvorak, Colemak or Turkish keyboard layout on, and Cmd+E in Pages is the key that types e
  there, also after a change of the layout. On a French one, a Cmd+A that you press during an Update goes to the
  editor, and a Cmd+Q does not quit the app after it.
- The shortcuts of the editor follow the keyboard layout. On a Hebrew layout Cmd+Q quits (it put in a fraction), and
  Cmd+S, Cmd+X and Cmd+C work on Dvorak, Colemak and Turkish layouts. Cmd+[, Cmd+{ and the other shortcuts with a sign
  have a key on each layout. Your own shortcuts from version 0.2.1 stay on their keys.
- Keys that you type fast around an insert come out right: no letter gets lost after Cmd+S with Fast Insert on or at
  the end of an insert, Option+E and then E gives é, a capital letter from a text expander stays a capital letter, and
  a two-key shortcut (Cmd+T, then N) works directly after Cmd+E.
- A clipboard manager can ignore the equation that the app puts on the clipboard for an insert: it is marked as
  temporary, and Universal Clipboard does not bring it to your other devices. Your own clipboard comes back with all its
  marks, such as that of a password.
- A copy from your iPhone or another device does not block the app during an insert, in the Edit menu or at a paste, and
  it is still on the clipboard after an insert. If its content does not come to this Mac in 3 seconds, the app stops
  with a message (MTR-309) and changes nothing.
- An equation keeps the sizes, styles, spacing and upright function names that it was made with. When you had changed
  them for new equations, an old equation got the new ones when it was only opened and closed. An equation from version
  0.2.1 or older can have no such data: it still opens with the ones for new equations.
- Paste into an empty editor keeps the sizes, styles and spacing of the copied equation. An equation from a newer
  version of the app gives a message, not its data as text.
- Undo takes back new sizes, spacing, styles and function names of the equation, from a dialog or a preferences file, and
  Redo brings them back. Undo took back the typing before them and left them. One use of a dialog is one step. What new
  equations get does not go back.
- Undo, Redo, Cut, Copy, Paste and Select All work in the Save and the Open panel of macOS. The Edit menu does not say
  Undo Paste in the editor after a paste in a dialog.
- Select with the mouse: a drag, Shift+click, and a double-click for the slot. Shift+Cmd+S selects the slot,
  Shift+Cmd+Left and Right go over a template, and the keys of macOS with Shift, Option+arrow, Option+Delete and
  Cmd+Delete work. Copy, Copy as LaTeX and Copy as MathML take the selection when there is one.
- The color for new text stays until you choose another one: it was lost after a click, after an Undo and in the
  second slot of a template. Greek letters, symbols, one-shot letters, toolbar expressions and TeX get it too, and
  single characters also get the size.
- With a template selected, the status bar and the check marks in the Style and Size menus show the style and the size of
  what is in it: 24 for a fraction with a size of 24. The status bar showed Math and the size around it.
- Size > Full, and each other size with a name, also resets the characters in a fraction, a script or another template
  after Size > Other or Larger. They kept the size from before.
- With more than one line, the insertion point goes to a line, also after a click beside, above or below the lines. The
  next letter went beside all the lines, at half height. To write beside the lines of the main line, use the arrow keys.
- Change Matrix keeps the alignment of each column and row when you do not choose another one, and the partition lines
  when you type a size with two digits, such as 12. One use of the Matrix dialog is one Undo step.
- The ' key types a prime (f′), as from the Embellishments palette and TeX entry, and it does not touch the f. A curly ’
  after a letter, as in f’(x) from Pages or a web page, is the same prime, and ” is two. In the Text style they stay
  apostrophes and quotation marks. Backspace takes one prime at a time.
- An italic f has free space to its prime, to a root, a bar, a box, a bracket of a bra-ket or a fraction next to it. They
  touched. The same for j, slanted capitals and small Greek letters. An old equation gets the new space when you open it
  and put it in again: it is up to 2 pt wider there.
- A name with a limit, such as lim, max or argmax, has the space of TeX to what follows it: more before a fraction and an
  f, and no space before a typed parenthesis. An old equation gets the new space when you open it and put it in again.
- The bars and the arrows of two letters next to each other do not run together. M̅ and then N̅ looked like the bar of the
  product MN. An old equation gets the shorter bar when you open it and put it in again.
- In Format > Align At =, a line that starts with its = has it exactly under the = of the other lines.
- The editor shows a part of an equation that you moved to the left, and the tail of a large f. They were outside the
  view, and no scroll got there. The picture in Pages was right.
- A pasted letter with a separate accent or mark, as in café from a file name, x̄ or v⃗, goes in as one letter with its
  accent. The accent came after the letter.
- An accent from the popup that shows when you hold a key replaces the letter. It went in after it.
- Hebrew and Arabic text in an equation reads from right to left, and Arabic letters join. The letters were in the wrong
  order. The insertion point shows where the next letter goes.
- A click in the equation, a pick from the toolbar or a menu, and Undo or Paste with the mouse end the first key of a
  two-key shortcut: Cmd+T, a click and n types an n. It gave an nth root.
- The dialogs take a decimal comma where the region of the Mac uses one (10,5). With a value that a dialog cannot take, it
  stays open, marks the field and says what the field takes; before, it closed and dropped the value. Functions
  Recognized also adds a name that is still in the field at OK.
- An open dialog, such as Define Sizes, closes when its editor closes or hides, as with Cancel. It stayed open and
  changed the next equation. The Colors panel of macOS closes with each dialog that uses it.
- A click on Simple or Advanced in Define Styles keeps your changes when that form shows already.
- With another toolbar size the open editor stays on its screen: it moves when it would go over the edge, and it is not
  wider than the screen. Back to a smaller size it gets its width from before.
- Save to File in Equation Preferences adds `.mtrprefs` to a name that does not have it. A recent preferences file that
  is gone leaves the Preferences menu when you choose it, and a file that cannot be opened has a message with the reason.
- VoiceOver reads the equation as words, such as "x to the power of 2" or "fraction, a over b", with the insertion point
  and the selection. It reads the name of each field, popup and button in the dialogs, and the keys in Customize Keyboard.
- Customize Keyboard names the command of each key that is in use, such as Cmd+/, the first keys of two-key shortcuts and
  the menu keys. The tooltips and the status bar show your keys. Reset Selection brings a standard key back also when
  another command has it now, and says which one.
- Customize Keyboard does not take keys that cannot work: a letter alone as the first key (you could not type it any
  more), the first key of two-key shortcuts alone, such as Cmd+T, a key that is always a menu command, such as Cmd+W, and
  Esc as the second key. It says why. Such a letter, menu key or Esc that you assigned before has no effect any more.
- Customize Keyboard works from the keyboard: Tab and Shift+Tab leave its key field, the field has a focus ring, and Esc
  closes the dialog, as each other dialog. In the key field Esc is a key.
- TeX entry and pasted TeX read all that Copy as LaTeX writes, and more: function names, `\lim` and `\operatorname*{}` with
  their limits, `\limits` and `\nolimits`, `\binom`, `\{ \}`, `\%`, `\mathbb`, `\mathbf`, `\text`, marks, matrices, `cases`,
  `aligned`, `\color{red}` and other colors. These commands went in as their text. The user guide lists what they read.
- TeX entry and pasted TeX read `~` as a space, drop `$` signs, and drop the comments (`%` up to the end of the line) of
  TeX with more than one line. All of them went into the equation as characters. In one line `%` is a percent sign.
- Copy as LaTeX and Copy as MathML keep each mark over a bold, text or function character, and MathML over a number:
  a bold v with an arrow is `\vec{\mathbf{v}}`. Bold digits and small Greek letters are bold.
- Copy as LaTeX gives no LaTeX error for a row that starts with `[` or `*`, for a degree sign or a prime after a
  superscript, and for a `]` in the index of a root or in the label under an arrow. It keeps an empty last line of a pile.
- Copy as LaTeX writes a command for all double-struck capitals (`\mathbb{E}`), `\|`, `\lfloor`, `\lceil`, harpoons and the
  like, and for a letter with an accent (`\bar{y}` for ȳ). They were raw Unicode, which pdfLaTeX does not take.
- Extreme input does not crash or stall the editor: a very large size in Define Sizes, in the preferences or in an
  equation, TeX with thousands of open braces, and left scripts inside each other. The sizes have limits, and the status
  bar says when pasted or typed TeX is too large.
- `mtr render` uses the styles, sizes and spacing of the equation, and `mtr latex` and `mtr mathml` its function names.
  `mtr` reads an equation from a pipe, such as `mtr latex <(cat eq.json)`, and `-` is the standard input.
  `mtr dump eq.pdf > eq.json` gives a file that `mtr render` takes: the page size goes to standard error. A wrong number
  of arguments always ends with 64, and `mtr help <command>` works.
- Copy Diagnostics and Report a Bug show the crashes and hangs of the app on macOS 27, with their time and version. They
  do not take a short user name out of the middle of other words. The app writes its diagnostics file again after its log
  folder was deleted while it runs.
- The text of a bug report is not lost when the report cannot be saved or is not accepted: the form comes back with it.
  For a report that waited for a connection, the menu of the menu bar icon says so.
- Reset ID in Preferences > Privacy… deletes the telemetry events that wait. They went out two times, with the old ID and
  with the new one. Waiting events are now deleted after 7 days in each case, as PRIVACY.md says, also when the clock of
  the Mac changes, and Turn Off never makes a last send. Show Data Sent keeps the requests from before Reset ID.

## [0.2.1] - 2026-12-22

### Fixed

- File > Update (Cmd+S) works with Fast Insert on. It stopped with MTR-305 before.
- Keys typed during File > Update go into the editor, also with Fast Insert off. They went into
  Pages, and the next Cmd+W could add a second equation.
- When you switch to another app during File > Update, that app keeps the front and the keyboard.
  Before, the editor could take them back at the end of the Update.
- When you leave Pages at the start of an insert, the app does not say that Pages has no insertion
  point (MTR-206), and its message waits until you come back to Pages.
- When another program, such as a clipboard manager, writes to the clipboard during an insert, the
  app asks Pages again and does not add a second equation. If that program writes each time, the
  app stops with a message (MTR-307).
- When Pages is blocked during an insert, it does not paste your old clipboard text when it answers
  again. Your clipboard comes back after Pages has handled the paste. The same for Insert as
  Pages Equation: its LaTeX goes into Pages' equation dialog. One exception: you quit the app
  while Pages is blocked for more than 5 seconds.
- The app looks at the selection in Pages again before it replaces an equation. It could delete your
  own text when you clicked elsewhere in Pages while the editor was open on an equation
  selected as text, or when Pages stalled or lost the front and you closed the editor again.
- A click outside the editor during an insert stops the insert with a message (MTR-308 or MTR-403).
  Before, the app could delete a letter of yours, or set the baseline of your text and not of the
  equation.
- After an insert that stopped before the paste, the next close does not replace text that you
  selected in Pages in the meantime. The equation goes in after that text.
- When the baseline of an equation could not be set (MTR-403) and you click elsewhere in Pages, the
  next close does not add a second equation without a message.
- When an insert stops after it deleted the old equation, you can bring that one back with Edit > Undo
  in Pages, click it, and close the editor again: the new equation replaces it.
- On a busy Mac an insert does not stop with a message that Pages is busy, or that another app came to
  the front, when only the app itself was slow.
- When you hold Cmd+W a little too long, it closes only the editor, not the Pages window too.
- Letters that you type fast after Cmd+E, Cmd+S or Cmd+W keep their order. Before, a letter could go
  past the ones before it ("abcd" came out as "adbc").
- Cmd+Tab, Cmd+Space, Cmd+Q and other shortcuts of macOS that you press while the editor opens do not
  come back a moment later.
- After an insert that Pages did not answer, the next close sends nothing until Pages has handled the
  first one. If it does not find the first equation then, it says so (MTR-404) and does not add a
  second one.
- Keys that you type during an insert that fails do not replace your selected text or the equation.
- Your clipboard comes back also when you click or switch to another app while Pages is blocked,
  and when you quit the app in that time. A copy that you make in that time stays.
- An equation alone in the document can be changed or removed. The app deleted the old one and
  stopped with MTR-301 before.
- After File > Update you can click the new equation: the next close replaces it. The same for an
  equation that you opened from a text selection and then clicked.
- When you click elsewhere in Pages while the editor is open, the close takes less than a second to see
  that, not 8 seconds.
- Keys that you type during an insert do not go to another app when you switch to it just then.
- Insert as Pages Equation, right after an insert that Pages did not answer (MTR-302), keeps your
  clipboard.

### Known limits

- With Fast Insert on, one letter can get lost when you type fast directly after Cmd+S. Wait until
  the equation is in Pages, then type.
- With Fast Insert on, a close on a clicked equation takes about 2 seconds.

## [0.2.0] - 2026-12-22

**Upgrade note:** this release is signed with a new certificate (SHA-1
`55CA574DC094603EDECFA279965CA789D50E7574`). After the update, allow the app one more time in
System Settings > Privacy & Security > Accessibility. Later releases keep this certificate, so
they keep your permission.

**Known gap:** Help > Report a Bug keeps your report on your Mac in this release. A later release
sends the kept reports.

### Added

- Help: the user guide inside the app, Help > Report a Bug and Help > Copy Diagnostics.
- A welcome window on the first open, and Launch at Login in the menu bar menu.
- Messages when Pages is missing and when Cmd+E cannot be registered.
- Anonymous usage and error reports, on by default. They never hold equations, documents, clipboard
  data or keys. Turn them off in the notice after the setup, or in Preferences > Privacy.
- A designed app icon.
- The editor opens where the last one was.
- Keyboard route to the toolbar (Cmd+F5 to Cmd+F9, Cmd+F10 then a number).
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

- The app has its final bundle ID, `dev.barazany.mathtyperevival`. Settings from 0.1.0 go back to
  their defaults one time.
- `CFBundleVersion` is a build number that only goes up (the commit count), not the version.
- `scripts/release.sh` stops when the tag does not agree with the version, writes `SHA256SUMS`,
  and signs, notarizes and staples when a Developer ID is set.
- The cask downloads the zip from the public GitHub release: an install needs no GitHub login
  or token. `brew livecheck` finds new versions.
- A `v*` tag starts the release workflow, which publishes the release and updates the tap.

### Fixed

- Right-to-left paragraphs (Hebrew): the equation sits on the baseline.
- A PDF build error on close keeps the old picture in Pages.
- When Pages has no insertion point in the text, the app says so and keeps the equation in the
  editor. Before, the equation went in as a loose picture in the middle of the page.
- A missing STIX Two Math font gives a message, not a crash.
- The Debug menu is hidden in release builds.
- Cmd+Y redoes, as in MathType 6. One Cmd+Z in a dialog field undoes only the last edit.
- An equation keeps its own styles, sizes and spacing when you open it again, copy it or cut it.
- A superscript after a big operator's operand, accent widths, pile parentheses, and colors in
  LaTeX and MathML export.
- Dialogs stay light in Dark Mode, and the status bar shows the style and size of the selection.
- On a small screen, the Define dialogs keep clear of the editor's toolbar when there is room.
- Cmd+E in Pages: the key hold, the open, the Update and Insert as Pages Equation are more
  reliable when Pages is slow, loses the front, or is relaunched.
- Status bar shows one Color area; alerts carry the app icon; dialog controls fit.

## [0.1.0] - 2026-12-21

First pre-release, for the Homebrew cask. Signed with a local certificate, not notarized.

[Unreleased]: https://github.com/johnib/mathtype-revival/compare/v0.3.7...HEAD
[0.3.7]: https://github.com/johnib/mathtype-revival/compare/v0.3.6...v0.3.7
[0.3.6]: https://github.com/johnib/mathtype-revival/compare/v0.3.5...v0.3.6
[0.3.5]: https://github.com/johnib/mathtype-revival/compare/v0.3.4...v0.3.5
[0.3.4]: https://github.com/johnib/mathtype-revival/compare/v0.3.3...v0.3.4
[0.3.3]: https://github.com/johnib/mathtype-revival/compare/v0.3.2...v0.3.3
[0.3.2]: https://github.com/johnib/mathtype-revival/compare/v0.3.1...v0.3.2
[0.3.1]: https://github.com/johnib/mathtype-revival/compare/v0.3.0...v0.3.1
[0.3.0]: https://github.com/johnib/mathtype-revival/compare/v0.2.1...v0.3.0
[0.2.1]: https://github.com/johnib/mathtype-revival/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/johnib/mathtype-revival/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/johnib/mathtype-revival/releases/tag/v0.1.0
