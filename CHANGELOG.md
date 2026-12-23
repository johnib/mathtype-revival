# Changelog

All notable changes to this project are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).
The version is set in one place: `Sources/MathCore/Version.swift`.

## [Unreleased]

### Added

- TeX that you type or paste can have `\cfrac`, `\mathcal`, `\bmod`, `\pmod`, `\label`, and `\begin{equation}` around it.
- The menu of the menu bar icon shows the version, and also the commit for a build that is not a
  release. Click the line to copy it. About and Copy Diagnostics show the same text.

- About shows the owner of the MathType trademark, and that this project is not connected with it.

### Changed

- The equation goes into Pages faster: the app waits for what Pages shows, with no fixed pause after
  each key.
- A close on a clicked equation is faster, most of all with Fast Insert on: after it deletes the old equation, the
  app waits only a moment for the menus of Pages.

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
  clipboard. It put the equation on the clipboard, with no message.
- The title of an editor from New Equation does not name the Pages document in front: its equation goes on the clipboard.
- When another app or a shortcut of macOS has Cmd+E, the app says so (MTR-102) at the second press in Pages. The message
  never came.
- A bug report that waited for a connection and was not accepted is not lost: the menu of the menu bar icon says so, and
  the form opens with its text.
- Cancel in the alert for the Accessibility permission goes back to Pages.
- Cmd+E in Pages, and New Equation, close the welcome and open the editor. The editor could open behind the welcome and
  take no keys. With another alert or form of the app open, that one comes to the front.
- The app writes its diagnostics file again after its log folder was deleted while it runs.
- An equation in an empty line keeps the paragraph style, font, size and color of the line, also for the text after
  it. Pages changed the line to "Default", Helvetica 12. The same for an equation that you edit alone in its line.
- An insert in a list item sets the equation on the baseline. It stopped with MTR-401.
- An edit of an equation that is alone in the document takes less than a second. It took more than 3 seconds.
- After the message that the old equation is not selected (MTR-303), a click on that equation and a close replace it.
  Each close said that Pages has no insertion point.
- In a table cell, Cmd+E after a double-click on an equation opens that equation. It opened an empty editor, and the
  close put a second equation beside the old one.
- With a table cell selected, and not its text, the messages say what to do: double-click the cell or the equation. For
  a cell with only an equation, MTR-304 said that more than the equation was selected. Each message begins with a
  capital letter and ends with a full stop.
- An edit of an equation directly before another equation, selected as text, replaces it. It stopped with MTR-303.
- A change in Functions Recognized does not change the look of old equations: each equation keeps the names that it
  was made with.
- With a Hebrew, Arabic, Russian or Greek keyboard layout on, an equation goes into Pages as fast as with a Latin one
  and sits on the baseline. It took 9 s and stopped with MTR-403, and the equation stayed selected in Pages.
- An insert works with a Dvorak, Colemak or Turkish keyboard layout on, and Cmd+E in Pages is the key that types e
  there, also after a change of the layout. On a French one, a Cmd+A that you press during an Update goes to the
  editor, and a Cmd+Q does not quit the app after it.
- A capital letter that a text expander types during an insert stays a capital letter.
- A two-key shortcut (Cmd+T, then N) works directly after Cmd+E in Pages and during an Update. Its second key was
  lost.
- Undo of a paste into an empty editor also takes back the sizes, styles and spacing of the pasted equation.
- Change Matrix keeps the alignment of each column and row when you do not choose another one, and changes nothing
  when you change nothing. One use of the Matrix dialog is one Undo step.
- The color for new text stays until you choose another one: it was lost after a click, after an Undo and in the
  second slot of a template. Greek letters, symbols, one-shot letters, toolbar expressions and TeX get it too, and
  single characters also get the size.
- Select with the mouse: a drag, Shift+click, and a double-click for the slot. Shift+Cmd+S selects the slot,
  Shift+Cmd+Left and Right go over a template, and the keys of macOS with Shift, Option+arrow, Option+Delete and
  Cmd+Delete work. Copy, Copy as LaTeX and Copy as MathML take the selection when there is one.
- Paste into an empty editor keeps the sizes, styles and spacing of the copied equation. An equation from a newer
  version of the app gives a message, not its data as text.
- An equation keeps the sizes, styles and spacing that it was made with. When you had changed them for new
  equations, an old equation got the new ones when it was only opened and closed.
- A close or an Update with an open TeX entry does not lose the typed TeX: it goes into the equation. If it is not
  complete or has an unknown command, the editor stays open and the status bar says why.
- The shortcuts of the editor follow the keyboard layout. On a Hebrew layout Cmd+Q quits (it put in a
  fraction), and Cmd+S, Cmd+X and Cmd+C work on Dvorak, Colemak and Turkish layouts.
- Cmd+[, Cmd+{, Cmd+T then |, and the other shortcuts with a sign have a key on each layout, also where the
  sign needs Option, such as German, French and Spanish.
- A close, an Update or a copy with an open TeX entry does not lose the typed TeX: it goes into the equation. If it
  is not complete or has an unknown command, the editor stays open and the status bar says why. Paste and Undo
  work on the TeX entry, not on the equation behind it.
- The dialogs take a decimal comma where the region of the Mac uses one (10,5). With a value that a dialog
  cannot take, it stays open, marks the field and says what the field takes; before, it closed and dropped
  the value. Functions Recognized also adds a name that is still in the field at OK.
- Customize Keyboard names the command of each key that is in use, such as Cmd+/, the first keys of two-key
  shortcuts and the menu keys. It does not assign a key that the menu always gets, such as Cmd+W. The
  tooltips and the status bar show your keys.
- Extreme input does not crash or stall the editor: a very large size in Define Sizes, in the preferences or
  in an equation, TeX with thousands of open braces, and left scripts inside each other. The sizes have
  limits, and the status bar says when pasted or typed TeX is too large.
- Hebrew and Arabic text in an equation reads from right to left, and Arabic letters join. The letters were
  in the wrong order.
- After a Hebrew word in an equation the insertion point is where the next letter goes, at the left of the
  word. With another keyboard layout or style it moves to where that character goes.
- A clipboard manager can ignore the equation that the app puts on the clipboard for an insert: it is
  marked as temporary. Your own clipboard comes back with all its marks, such as that of a password.
- Universal Clipboard does not bring the equation that the app puts on the clipboard for an insert to
  your other devices.
- A copy from your iPhone or another device does not block the app during an insert, and it is still on the
  clipboard after it. If its content does not come to this Mac in 3 seconds, the app stops with a message
  (MTR-309) and changes nothing.
- The Edit menu and Paste in the editor do not block the app when the clipboard has a copy from another
  device. Paste waits for it up to 3 seconds, and the status bar says so.
- Your clipboard is not empty after an insert. It could be, when the app looked at the clipboard in the
  moment in which Pages had cleared it for its copy and had not written the copy yet.
- The copy that Pages makes when the app looks at the selection leaves the clipboard after some
  milliseconds, not at the end of the insert. A clipboard manager rarely sees it.
- After the close on a clicked equation that floats on the page, Pages has no insertion point. The
  message says so (MTR-206), not that Pages did not answer in time. An empty close removes such an
  equation with no message.
- When Pages has no insertion point at Cmd+E, the editor says so at once in its status bar, not only at the
  close (MTR-206). The message about a dialog in Pages (MTR-204, MTR-402) says which dialog it is.
- The message after an insert that stopped says what the next close really does. Cmd+E on two selected
  equations, or on one that floats on the page, says that the app cannot replace them (MTR-304) and how to
  go on; before, the close said that the equation was no longer selected (MTR-303).
- With Fast Insert on, no letter gets lost when you type fast directly after Cmd+S.
- A key that you press in the moment when an insert ends cannot get lost in the app any more.
- An accent key such as Option+E directly after Cmd+E, and then the letter, gives the letter with its accent
  (é). With Fast Insert off, the accent could get lost.
- Reset ID in Preferences > Privacy… deletes the telemetry events that wait. They went out two times, with the
  old ID and with the new one. Waiting events are now deleted after 7 days in each case, as PRIVACY.md says,
  and Turn Off never makes a last send. Show Data Sent keeps the requests from before Reset ID.
- A bug report that waits for a connection goes out one time, also when two sends start at the same time.
- Copy as LaTeX and Copy as MathML keep each mark over a bold, text or function character, and MathML over a number:
  a bold v with an arrow is `\vec{\mathbf{v}}`. Bold digits and small Greek letters are bold.
- Copy as LaTeX gives no LaTeX error for a row that starts with `[` or `*`, for a degree sign or a prime after a
  superscript, and for a `]` in the index of a root or in the label under an arrow.
- Copy Diagnostics and Report a Bug show the crashes and hangs of the app on macOS 27, with their time and version.
  They do not take a short user name out of the middle of other words.
- TeX entry and pasted TeX read all that Copy as LaTeX writes: function names, `\{ \}`, `\%`, `\mathbb`, `\mathbf`,
  `\text`, marks, matrices, colors and more. Scripts work in the index of a root, and `$` signs are dropped. The user
  guide lists the commands.
- Copy as LaTeX keeps an empty last line of a pile. The color of a mark over a space is kept.
- `mtr render` uses the styles, sizes and spacing of the equation, and `mtr latex` and `mtr mathml` its function names.
  `mtr dump eq.pdf > eq.json` gives a file that `mtr render` takes: the page size goes to standard error. A wrong
  number of arguments always ends with 64, and `mtr help <command>` works.
- A close or a copy with an open TeX entry takes `{x^2}^3`. The status bar said that the TeX is not complete.
- TeX entry puts the script of `\lim`, `\max`, `\min`, `\sup`, `\inf`, `\det` and the like, and of `\underbrace` and `\overbrace`, under
  or over it, and `\limits` and `\nolimits` decide. It was at the right. Copy as LaTeX writes `\lim\limits_{x\to0}`, and
  `\nolimits` where the script is at the right.
- TeX entry reads `\operatorname*{argmax}_{x}` as the upright name argmax with x under it. It gave `*argmax`.
- A TeX row can start with a bracket on a new line: `\\`, a new line and `[0,1]`. The bracket and what is in it got
  lost with no message.
- TeX entry puts the lines of `aligned`, `align` and `split` where their `&` is, also before a `+` or a word, and `align`
  takes more pairs in a line with no gap in a pair. A line that starts with its `=` has it under the `=` of the
  other lines, also with Format > Align At =.
- TeX entry reads `~` as a space and `$x>0$` in `\text{}` as math, and drops the comments (`%` up to the end of the line)
  of pasted TeX with more than one line. In one line `%` is a percent sign. All of them went into the equation as
  characters, with no message.
- TeX with more than one line keeps its lines when you paste it into an open TeX entry. The status bar shows ↵ for each
  new line.
- `\mathbb{1}`, and any other character that `\mathbb` does not have, is not known, as other unknown TeX. It was a plain 1.
- Copy as LaTeX writes the command for all double-struck capitals (`\mathbb{E}`), `\|`, `\lfloor`, `\lceil`, harpoons and
  the like, also in an upright name such as `\mathrm{\Delta G}`. They were raw Unicode, which pdfLaTeX does not take.
- TeX entry and pasted TeX keep the colors of the TeX: they came out in the color for new text. `\color{red}` and the
  other standard color names work too, and the status bar says when a color is not known.
- A pick from the toolbar or a menu during TeX entry puts the typed TeX in first, as Return does. The TeX went into the
  new template, or into another place.
- Your own shortcuts from version 0.2.1 stay on their keys with a French, German, Dvorak or other layout that is not
  U.S.
- Report a Bug does not say that a report will be sent later when it could not be saved, for example with a full disk.
  The form comes back with your text and says so.
- `mtr` reads an equation from a pipe, such as `mtr latex <(cat eq.json)`, and `-` is the standard input.
- Telemetry does not wait for days after the clock of the Mac goes back, and an event from a wrong time in the future
  is deleted after 7 days too.
- A click in the equation during TeX entry puts the typed TeX in first, where you typed it. It went to the place of the
  click.
- Report a Bug comes back with your text when a report is not accepted. The text was lost.
- The insertion point has no place beside the lines that Return makes in a slot of a template: Up, Down, Tab, a paste,
  a new template around the lines and a click go to a line. The next letter went beside the lines, at half height.
- A click beside, above or below the lines of the main line goes to the nearest line, and so do a drag and Shift+click.
  The next letter went to the right of all the lines, at half height. The arrow keys still go there.
- Save to File in Equation Preferences adds `.mtrprefs` to a name that does not have it. A file that was saved without
  it still opens.
- TeX entry gives `cases` a second column only when a row has an `&`. Without one, an empty column made the equation
  too wide.
- The status bar shows the size of what is in a selected template: 24 for a fraction with a size of 24. It showed the
  size around it.
- With a template selected, the Style in the status bar and the check marks in the Style and Size menus show what is in
  it. The style was always Math, and the menus had no check mark.
- Undo, Redo, Cut, Copy, Paste and Select All work in the Save and the Open panel of macOS, with the keys and in the Edit
  menu. They did nothing there. With the Colors panel in front of a dialog, they work in the Colors panel.
- The Edit menu says Undo and Redo in the editor also after a paste in a dialog. It said Undo Paste in each later editor.
- Undo takes back new sizes, spacing, styles and function names of the equation, from a dialog or a preferences file, and
  Redo brings them back. Undo took back the typing before them and left them. One use of a dialog is one step. What new
  equations get does not go back.
- The ' key types a prime (f′), as from the Embellishments palette and TeX entry, and it does not touch the f. In the Text
  style it types an apostrophe. A ' in an old equation gets the same look when you open it and put it in again. Backspace
  takes one prime at a time.
- A curly ’ after a letter, as in f’(x) from Pages or a web page, is the same prime, pasted, typed or in TeX, and ” is
  two. In the Text style, and at the end of a quotation, it stays as it is.
- TeX entry reads `\binom{n}{k}`, `\dbinom` and `\tbinom` as n over k in parentheses, and Copy as LaTeX writes `\binom`. The
  command went into the equation as its text.
- A name with a limit, such as lim, max or argmax, has the space of TeX to what follows it: more before a fraction and an
  f, a thin space after limsup, argmax and other names, which had none, and no space before a typed parenthesis. An old
  equation with one of these gets the new space when you open it and put it in again.
- An italic f has free space to its prime (f′), to a root, a bar, a box or a fraction after it, and to a fraction or a
  subscript before it. They touched. The same for j, slanted capitals and small Greek letters where they touched. An
  old equation with one of these gets the new space when you open it and put it in again: it is up to 2 pt wider there.
- Size > Full, and each other size with a name, also resets the characters in a fraction, a script or another template
  after Size > Other or Larger. They kept the size from before.
- Text with a separate accent, as in file names and some PDFs, goes in with one character for the letter and its accent:
  café has four. The accent came after the letter.
- An accent from the popup that shows when you hold a key replaces the letter. It went in after it.
- The bars of two letters next to each other do not run together: an over-bar or under-bar is as long as its letter is
  wide. M̅ and then N̅ looked like the bar of the product MN. An old equation gets the shorter bar when you open it and
  put it in again.
- The editor shows a part of an equation that you moved to the left, and the tail of a large f. They were outside the
  view, and no scroll got there. The picture in Pages was right.
- A click in the equation ends the first key of a two-key shortcut: Cmd+T, a click and n types an n. It gave an nth
  root.
- Change Matrix keeps the partition lines when you type a size with two digits, such as 12.
- An open dialog, such as Define Sizes, closes with its editor, as with Cancel. It stayed open and changed the next
  equation.
- Reset Selection in Customize Keyboard brings a standard key back also when another command has it now, and says which
  one.
- Customize Keyboard does not take a letter alone as a shortcut: the letter could then not be typed. The first key needs
  Cmd or Control, or it is a function key. A letter that you assigned before types again.
- A click on Simple or Advanced in Define Styles keeps your changes when that form shows already.
- The Colors panel of macOS closes with Workspace Preferences and with New… and Edit… of Edit Color Menu, as it does with
  Color > Other….
- With another toolbar size the open editor stays on its screen: it moves when it would go over the edge, and it is not
  wider than the screen. Back to a smaller size it gets its width from before. A new editor is on the screen as a whole too.
- A recent preferences file that was moved or deleted leaves the Preferences menu when you choose it, and the message
  says that the file is not there.
- VoiceOver reads the equation as words, such as "x to the power of 2" or "fraction, a over b", with the insertion point
  and the selection. It reads the name of each field, popup and button in the dialogs, and the keys in Customize Keyboard.
- Customize Keyboard does not take the first key of a two-key shortcut, such as Cmd+T, alone, and says which shortcut
  needs it. It stopped all shortcuts that start with that key.
- Customize Keyboard does not take a key that is always a menu command, such as Cmd+W, as the second key of a shortcut.
  The menu got it: Cmd+T, Cmd+W closed the editor. A shortcut of that kind that you have already is not in the list any more.
- Customize Keyboard does not take Esc as the second key of a shortcut: Esc cancels the first one. It took it, and the
  shortcut did nothing.
- A preferences file that cannot be opened, for example with no read permission, has a message with the reason, and stays
  in the Preferences menu.
- An open dialog also closes when the editor hides: for Insert as Pages Equation, and when you go to a dialog in Pages.
- The key field of Customize Keyboard has a focus ring when it has the keyboard.
- Tab and Shift+Tab leave the key field of Customize Keyboard. The field took them as a shortcut.
- Esc closes Customize Keyboard, as each other dialog. In its key field Esc is a key.
- The arrows of two letters next to each other do not run together, as for the bars. An arrow or a harpoon from the
  Embellishments palette takes the length that is nearest to its letter, as an arrow template does.
- An italic f in a bra-ket does not touch the brackets and the bar. An old equation gets the new space when you open it
  and put it in again.
- A pick from the toolbar or a menu also ends the first key of a two-key shortcut, as a click in the equation does.
- Pasted text with a mark that has no composed letter, such as x̄, p̂ or v⃗, gives the letter with the mark of the
  Embellishments palette. The mark came after the letter. The same in TeX, and Copy as LaTeX writes `\bar{x}`.
- Copy as LaTeX writes a command for a letter that has its accent in it: `\bar{y}` for ȳ, `\hat{y}` for ŷ, `\acute{e}`
  for é. LaTeX does not take the letter itself in math. In Text style it stays the letter. TeX entry reads all of them.
- Undo, Redo, Cut and Paste from the Edit menu with the mouse also end the first key of a two-key shortcut.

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

[Unreleased]: https://github.com/johnib/mathtype-revival/compare/v0.2.1...HEAD
[0.2.1]: https://github.com/johnib/mathtype-revival/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/johnib/mathtype-revival/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/johnib/mathtype-revival/releases/tag/v0.1.0
