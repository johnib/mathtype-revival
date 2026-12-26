# MathType Revival user guide

MathType Revival is an equation editor for Apple Pages. It works like MathType 6: press Cmd+E in
Pages, build the equation, close the window. The equation goes into the text.

## Install

With Homebrew:

```sh
brew install --cask johnib/tap/mathtype-revival
```

The details (first launch, upgrade, uninstall) are in
[the install guide](https://github.com/johnib/mathtype-revival/blob/main/docs/install.md).

By hand:

1. Unzip `MathTypeRevival-<version>.zip`.
2. Move `MathTypeRevival.app` to the Applications folder (or any folder you like).
3. Open it. The app has no Dock icon while it waits. It lives in the menu bar (a small
   radical icon).

To build the zip yourself: `scripts/release.sh`. It writes `build/MathTypeRevival-<version>.zip`
and prints its SHA-256.

## Tested versions

The app needs an Apple silicon Mac, macOS 15 or later, and Pages in English (it finds the Pages
controls by their English names). These are the setups the project has tested:

| macOS | Pages | Pages language | Mac | Result |
|---|---|---|---|---|
| 27.3 | 16.0 (Creator Studio) | English | Apple silicon | Works |

The menus must be in English, but the document text can be in any language. Right-to-left
paragraphs work: insert, Update, edit again, remove and Fast Insert were checked in a Hebrew
paragraph (at the start, in the middle and at the end of a line). Arabic has not been tested.

Other versions may work, but nobody has tested them. If you use another version, a report of
what works and what does not is welcome (open an issue).

## First launch

The first time it opens, the app shows a welcome: it lives in the menu bar (the √ icon), Cmd+E in
Pages opens the editor, and, if needed, how to allow Accessibility. Its "Open … at login" box and
the menu-bar item Launch at Login start the app when you log in. If Pages is not installed, the app
says that Cmd+E does nothing until it is (New Equation still works). Cmd+E in Pages, or New Equation, closes the
welcome and opens the editor. With another message or form of the app open, that one comes to the front.

If another app or a shortcut of macOS uses Cmd+E, the editor does not open. With the Accessibility permission on, the
app says so at the second press (MTR-102). It cannot see this when the other program takes the key before all others, as
some keyboard tools do. Quit that app or change its shortcut, or for macOS look in System Settings > Keyboard >
Keyboard Shortcuts. Then press Cmd+E in Pages again.

## Accessibility permission (once)

The app types Cmd+C and Cmd+V in Pages for you and sets the baseline of the equation. macOS must
allow this once.

In Pages, press Cmd+E. If the app may not work with Pages yet, it says so. Click **Continue**: System Settings
opens, and a small window beside it shows what to click. That window says "Ready" when it is done.

On macOS 27.3 and later, the page has the name "System & App Protection Override":

1. Click **+** under the list, and choose **MathTypeRevival**. It is under "Recently Requested". If it is in the list already, click ⓘ next to it, and go to step 3.
2. Click the blue button **Choose Apps**.
3. Click **+** in the new window, choose Pages, and click **Open**.
4. Use Touch ID or your password when macOS asks.
5. Next to Pages, change "Ask First" to **Always**. Click **Done**.

The app needs only Pages, not "Override System Protections". With Pages on "Ask First", macOS asks you again each
day, and the app cannot work with Pages until you answer.

Before macOS 27.3, turn on the switch next to MathTypeRevival in Privacy & Security > Accessibility.

macOS ties the permission to the app's signature. A build with a new signature must be allowed
again.

## Put an equation into Pages

1. Put the text caret where the equation goes.
2. Press Cmd+E. The Equation window opens.
3. Type the equation. Use the palettes or the shortcuts below.
4. Press Cmd+W (File > Close and Return to Pages).

The equation goes in at the caret, on the text baseline. The caret is after it, so you can go on
typing. An empty equation puts nothing in. Your clipboard is kept.

What counts is the insertion point at the close, not the one at Cmd+E. While the editor is open, you can click another
place in Pages: the equation goes there. The same when another document is in front then, although the title of the
editor has the name of the first one.

When Pages has no insertion point in the text at Cmd+E, the editor opens with a hint in the status bar.
You can type the equation first, but click in the text in Pages before you close the editor. Without an
insertion point the close puts nothing in (MTR-206). The hint goes away when you go to Pages.

When Pages shows a dialog, the app stops with MTR-204 (nothing is in) or MTR-402 (the dialog came during
the insert). Answer the dialog in Pages first. Pages can ask such a question at the first change of a
document, for example when it cannot save it. With some answers Pages takes the equation out again.

Do not click in Pages before the equation is in. If you do, the app stops, because it cannot know
where the insertion point is. A click in the editor itself does not stop an Update.

### If the app stops with a message

The equation is then still in the editor. The message says what to do for your case:

| Message | What happened | What to do |
|---|---|---|
| MTR-204 | Pages shows a dialog. Nothing was pasted. | Close the dialog first. Then as for MTR-301. |
| MTR-206 | Pages has no insertion point in the text. Nothing was pasted. | As for MTR-301. In a table, double-click the cell first: Tab selects the cell and a click the table, not the text. |
| MTR-301, MTR-302 | Pages did not answer in time. Nothing was pasted. | New equation: click in the text where it goes, then close the editor. Equation that you opened: click it in Pages, then close the editor. |
| MTR-303 | The equation to replace is not selected in Pages, or not alone. The old one stays. | Click the old equation, then close the editor to replace it. Or click in the text where the new one goes, then close the editor; the old one stays then. |
| MTR-304 | Cmd+E opened no editor: the selection is not one equation in the text. | Click only the equation, then press Cmd+E. In a table, double-click the cell, then double-click the equation. For an equation that floats, see [below](#edit-an-equation-again). |
| MTR-305 | You went to another app before the paste. | As for MTR-301. |
| MTR-307 | Another program, such as a clipboard manager, changed the clipboard each time that the app looked at the selection, or directly before a paste. | If text of that program is in the document now, choose Edit > Undo in Pages. Turn that program off for Pages. Then as for MTR-301. |
| MTR-308 | You used the mouse. The message says if this was before or after the paste. | Before the paste: as for MTR-301. After it: as for MTR-401. |
| MTR-306, MTR-401, MTR-402 | The app stopped after the paste. The equation may not be in the document. | Look at the text. If the equation is there, click it, then close the editor. If it is not there, click where it goes, then close the editor two times: the first close looks for the equation again (MTR-404), the second one puts it in. |
| MTR-403 | The equation is in the document, but not finished. It can sit too high. | Click it in Pages, then close the editor to replace it. |
| MTR-404 | The app did not find the equation at the insertion point. This close put nothing in. | If the equation is there, click it, then close the editor. If it is not there, click where it goes, then close the editor. |

If the app stops after it began to delete the old equation, the message says so. Choose Edit > Undo in
Pages, one or two times, to bring the old one back. If it is there, click it, then close the editor: the new one
replaces it. If not, click in the text where the new one goes, then close the editor.

If you closed the editor with an empty equation, there is no editor to close again. The message then
says that the equation could not be taken out: click it in Pages and press Delete.

After MTR-401 Pages can still paste later. The equation then stays on the clipboard until Pages has
handled the paste, or until you copy something or quit Pages. If you quit MathType Revival in that
time, it waits for Pages for 5 seconds, then it puts your clipboard back. If Pages is still blocked
after that, it can paste your old clipboard when it answers again.

To replace or remove an equation, the app copies the selection in Pages and looks at it. With Fast
Insert, for an equation that you clicked, it looks only at Pages' menus.

If the clipboard has a copy from your iPhone or another device, the app first waits until its content is on
this Mac, up to 3 seconds. An insert before that would lose it. If it takes longer, the app stops with
MTR-309, and the copy goes on. Try again a moment later, or copy something on this Mac.

A photo or another file from your iPhone also stops the app with MTR-309, because macOS does not let an app keep such a
file. Your equation stays in the editor, and the photo stays on the clipboard. Paste the photo where you need it. Then copy
something on this Mac, and close the editor again.

Tip: if you use a clipboard manager, turn on its option to ignore temporary content (in Paste:
"Ignore transient content"). Then it does not keep the equations that the app inserts.

The app keeps the keys that you type while the equation goes in, and types them after it. If the
app stops with a message, it drops these keys with a beep when it does not know a safe place for
them. It also drops shortcuts such as Cmd+Tab: press them again.

To delete an equation from the editor, empty it (Cmd+A, Delete) and close: the equation that
File > Update put in, or the one you opened to edit, is taken out of Pages.

## Fast insert

Close and Return brings Pages to the front and puts the equation in: about 0.7 s on the test
Mac. With Fast Insert on (status menu > Fast Insert (Keep Pages in Front)), the editor opens
as a panel over Pages and Pages stays the active app, so it takes about 0.5 s. A change of an
equation takes about 0.2 s more. While the panel is open the menu bar shows Pages' menus;
the editor's shortcuts still work. Off by default; the change applies from the next open.

## Edit an equation again

1. Click the equation in Pages once (or select only it with Shift+arrow). In a table a click does
   not select it: double-click the cell for an insertion point, then double-click the equation. Pages highlights it.
2. Press Cmd+E. The editor opens with that equation.
3. Change it and press Cmd+W. The new equation replaces the old one.

Leave the old equation selected until the close. When you click another place or another document before it, the changed
equation goes in there as a new one, and the old one stays.

Select only one equation. With two selected, or with text around it, Cmd+E opens no editor and says
why (MTR-304). The same for an equation that floats on the page: the app cannot replace it there.
Copy it (Cmd+C), click in the text where it goes, press Cmd+E and paste it into the editor (Cmd+V).
Close the editor, then delete the one that floats.

With only a caret, Cmd+E always opens a new, empty equation, even right after an existing one
(as in MathType).

To use an equation again at another place in Pages, select it with Shift and an arrow key (press it two
times: the picture, and the invisible character after it). Then copy and paste. A copy of an equation
that you clicked floats on the page and is not in the text (#621).

## File > Update

File > Update (Cmd+S) puts the equation into Pages and keeps the editor open. The next Update or
Cmd+W replaces that equation. Do not move the caret in Pages between the two.

Pages gets the keyboard while the equation goes in, and the editor gets it back after that. The
app keeps the keys you type in that time and puts them into the editor. If you switch to another app
in that time, that app keeps the keyboard; click the editor to go on.

## New Equation

New Equation in the menu of the menu bar icon opens an editor that belongs to no document. Its close (Cmd+W) puts the
equation on the clipboard, in place of what was there, for a paste into any app. File > Update (Cmd+S) does the same
and keeps the editor open. An empty editor changes nothing.

To put the equation into Pages, click in the text there and press Cmd+E. The editor comes back with your equation, and
its close puts the equation in at the insertion point and keeps your clipboard. What is selected in Pages stays: the
equation goes in after selected text, and with an equation clicked, nothing goes in (MTR-206). With nothing in the
editor, Cmd+E works as always: it opens the equation that is selected in Pages, or a new one.

## Minimize or hide the editor

You can minimize the editor (Cmd+M) or hide the app (Cmd+H) and go on in Pages. Cmd+E in Pages, New Equation, or a click
on the Dock icon brings the editor back with its equation. An open dialog of the editor closes when you minimize it, as
with Cancel. When an Update fails in that time, the editor comes back with the message. With Fast Insert on, Cmd+H puts
the editor into the Dock, the same as Cmd+M.

## Quit with an equation in the editor

When the editor has an equation that is not in a document, Quit asks first. Cancel (Esc) keeps the editor open, and Quit
Anyway throws the equation away. The same at a log out or a shut down, which Cancel stops, and when another program
quits the app. An insert that runs comes to its end first. The app does not ask for an empty editor, or for an
equation that you opened and did not change. An equation that New Equation put on the clipboard counts as safe.

## Zoom

View > Zoom sets how big the equation shows in the editor: 100% (Cmd+1), 200% (Cmd+2),
400% (Cmd+4), 800% (Cmd+8), or Other… (25% to 800%). The status bar shows it. The app keeps
the zoom for the next equation. Zoom does not change the size of the equation in Pages.

When the equation is wider or taller than the window, the equation area scrolls and keeps the
insertion point in view.

## Toolbar, ruler and preferences

The editor window, its palettes and its dialogs stay light in Dark Mode. The equation area is white,
as in MathType 6, and so is the picture that goes into Pages; with a dark window around it, the
status bar text would be light gray on white (#20). In the editor, Tab moves to the next slot, as in
MathType, so it does not move to the palette buttons; VoiceOver can press them.

VoiceOver reads the equation as words, such as "x to the power of 2" or "fraction, a over b", and what the insertion
point goes over when you move it. A part with more than one element has an end: "fraction, a plus b over c, end fraction".
In the dialogs VoiceOver reads the name of each field, with its unit.

View > Symbol Palettes (Cmd+Option+K), Template Palettes (Cmd+Option+T), Small Bar (Cmd+Option+F),
Large Tabbed Bar (Cmd+Option+L) and Small Tabbed Bar (Cmd+Option+S) show or hide each toolbar row.
View > Toolbar (Cmd+Option+B) hides the whole toolbar, View > Ruler (Cmd+Option+R) the ruler. The
app keeps these for the next equation. From the keyboard: Cmd+F5 goes to the symbol palettes, Cmd+F6 the template
palettes, Cmd+F7 the small bar, Cmd+F8 the large tabbed bar and Cmd+F9 the small tabbed bar.
The arrows move, Return opens a palette or inserts, and Esc goes back to the equation. Cmd+F10
then a digit 1-9 brings that tab to the front. On a Mac keyboard, the F keys may need Fn. macOS uses Cmd+F5 to turn VoiceOver on or off, so
Cmd+F5 reaches the app only when that system shortcut is off (System Settings > Keyboard >
Keyboard Shortcuts > Accessibility); the other keys still work. View > Show All (Shift+Cmd+Y) marks the MathType spaces
(thin, thick, em…) with gray boxes; View > Show Nesting (Shift+Cmd+N) gives each slot a gray
background, darker for deeper slots. Neither shows in the picture put in Pages.

Style > Define, Size > Define and Format > Define Spacing open beside the editor, so Apply shows
its effect on the equation. When the editor closes or hides, an open dialog closes too, as with Cancel. Define Styles has a Simple form (one primary font, one Greek and math
font set, Italic variables, Italic lower-case Greek) and an Advanced form (a font, Bold and Italic
per style); it opens in Simple when the styles fit it. The round ? button shows what the dialog does. With "Use for new equations" off, the change is for this equation only.
Each equation keeps the styles, sizes, spacing and upright function names that it was made with, also when you
change them for new equations later. To give an old equation the new ones, open it and choose Preferences > Equation Preferences >
Load from Preferences for New Equations. An equation from version 0.2.1 or older can have no such data:
it opens with the ones for new equations.

Undo and Redo go over such a change too. It is one step for one use of a dialog, also with Apply, and for a loaded file.
Undo changes only this equation: the preferences for new equations, and the list of Functions Recognized, stay as you set them.

A size or a spacing can have the decimal sign of your region or a point (10,5 or 10.5). With a value that
a dialog cannot take, OK keeps the dialog open, marks the field and says what the field takes: a size
from 1 to 1000 pt or %, a spacing from 0 to 10000 %.

Preferences > Equation Preferences loads the factory settings or the preferences for new equations,
or saves the current ones as the preferences for new equations. Load from File… and Save to File…
read and write the styles, sizes and spacing as a `.mtrprefs` file (this app's format, not MathType's
.eqp); a loaded file is also kept for new equations. Save to File… adds `.mtrprefs` to a name without it.

Preferences > Functions Recognized… lists the names the Math style sets upright (sin, cos, log…):
Add a name (1 to 15 Latin letters) or Remove one; Reset gives the factory list. A change is for
the open equation and new ones: an equation that you open later keeps the names that it was made with. Copy as LaTeX writes a
name TeX does not know as `\mathrm{...}`. Preferences > Cut and Copy Preferences… chooses what
Cut and Copy put on the clipboard: the equation picture (default), or LaTeX or MathML text, with
an optional translator-name comment and the equation data in a comment, so Paste in the editor gets
the equation back. Preferences > Workspace Preferences… sets the toolbar size (Small, Medium, Large), the insertion point and empty slot
thickness, the selection, background, empty slot and spaces colors, and the ruler units (inches,
centimeters, points, picas). The last 4 preference files saved or loaded are at the end of the
Preferences menu; choose one to load it (with Shift: for this equation only). A file
that is not there any more leaves the list when you choose it, with a message. A file that cannot be opened stays in it.

With Workspace Preferences > "Allow TeX language entry from the keyboard" on, a typed backslash
starts TeX entry: type the TeX (for example `\frac{a}{b}`, `x^{2}`, `\sqrt[3]{x}`, `\alpha`), see it in
the status bar, and press Return to put it in the equation (Escape drops it). An equation takes 32
templates inside each other; the status bar says so when TeX has more. With this option on,
pasted text with TeX markup is read as TeX too (see Cut, Copy and Paste).

A close (Cmd+W), an Update (Cmd+S), a copy, Select All, and a command from the toolbar or a menu that changes the
equation put the open TeX entry in first. If the TeX is not complete, or has a command that the app does not know,
the editor stays open, the command does nothing, and the status bar says what to
do. A click in the equation does the same, and then the insertion point goes to the place that you clicked. Nothing goes into Pages or on the clipboard then. Cmd+V puts text into the TeX entry; the status bar shows ↵ for a new line in it. Cmd+Z takes the TeX
entry away, and Cmd+Y brings it back.

The app reads all that its own Copy as LaTeX writes. It does not know all of TeX: a command that is not in this
list goes in as its text. A color that is not in it has no effect, and the status bar says so: press Return a
second time to go on without the color. Parts with no color of their own get the color for new text.

| What | Commands |
|---|---|
| Letters and symbols | The Greek letters, `\mathbb{R}` and `\mathcal{L}` with the other capitals, and the commands of the symbol palettes such as `\le`, `\to`, `\infty`, `\in`. `\{ \} \% \# \& \_ \$` give the character |
| Functions | `\sin`, `\log`, `\lim` and the other names of Functions Recognized; `\mathrm{name}`, `\operatorname{name}`, `\operatorname*{name}`; `\bmod` and `\pmod{n}` |
| Fractions and roots | `\frac`, `\tfrac`, `\dfrac`, `\cfrac`, `\binom{n}{k}` (also `\dbinom` and `\tbinom`, in the same size), `{a}/{b}`, `\sqrt{x}`, `\sqrt[3]{x}` |
| Scripts | `x^2`, `x_i`, `x'`, `90^\circ`; `{}^{14}C` for a script on the left |
| Sums and integrals | `\sum`, `\prod`, `\coprod`, `\bigcup`, `\bigcap`, `\int`, `\iint`, `\iiint`, `\oint`, `\oiint`, with `\limits` or `\nolimits`; `\mathop{}` |
| Fences | `\left( ... \right)` with `( ) [ ] \{ \} \langle \rangle \lfloor \lceil \|` and `.` for no fence; `\middle` |
| Marks | `\vec`, `\hat`, `\bar`, `\tilde`, `\dot`, `\ddot`, `\breve`, `\not`, `\cancel`; `\overline`, `\underline`, `\widehat`, `\overbrace`, `\underbrace`, `\overrightarrow`; `\overset{a}{b}`, `\underset{a}{b}`, `\boxed`; `\acute`, `\grave`, `\check` and `\mathring` for a letter that has the accent in it (é, å) |
| Labeled arrows | `\xrightarrow[below]{above}`, `\xleftarrow`, `\xleftrightarrow`, `\xrightleftharpoons` |
| Styles | `\text{...}` (the spaces stay; `$x>0$` and `\(x>0\)` in it are math), `\mathbf`, `\boldsymbol`, `\color[RGB]{255,0,0}`, `\color{red}` (also black, white, green, blue, cyan, magenta and yellow) |
| Rows and columns | `\begin{matrix}`, `pmatrix`, `bmatrix`, `vmatrix`, `cases`, `aligned`, and `array` with its columns, lines and `\hline`: `&` between cells, `\\` between rows |
| A whole equation | `\begin{equation}`, `equation*`, `displaymath` and `math` give what is in them. `\label{...}`, `\nonumber` and `\notag` are dropped |
| Spaces | `\,` `\;` `\quad`, `~`, and a backslash with a space. `$` signs are dropped |
| Comments | In pasted TeX with more than one line, `%` and the rest of its line are dropped, and `\%` is the percent sign. In one line `%` is the percent sign too |

A mark on one letter is a mark; on more, it is a template around them. After `\sum` and `\int`, one item with its
scripts is the operand.

The place of a script is that of TeX in a displayed equation: under and over `\sum`, `\lim`, `\max`, `\min`, `\sup`,
`\inf`, `\limsup`, `\liminf`, `\det`, `\gcd`, `\Pr`, `\operatorname*{}`, `\mathop{}` and the braces, and at the side of `\int`, `\log`, `\sin` and the
other names. `\limits` directly after one of these puts it under and over, `\nolimits` at the side.

`\\[2pt]` is the end of a row with a space, which the app does not use. As in LaTeX, a `[` after a space or a new
line belongs to the next row, so a row can start with `[0,1]`. Only in `array` it can still be the row space.

In `aligned`, `align` and `split` the lines meet at their `&`. Where that is not at the first relation symbol, as in
`&+ b`, the line gets an invisible alignment mark with no width: Format > Align At = uses it in place of the relation
symbol. An arrow key takes one more press there, and Delete removes it. With more pairs in a line
(`x &= 1 & y &= 2`) each pair is one column of a matrix.

Preferences > Customize Keyboard… lists the commands that have keys, by category. Select one, press
the new keys in "Enter new shortcut key(s)" ("Assigned to" names the command that has them now) and
click Assign; Remove takes away the key chosen in Current keys; Reset Selection and Reset All bring
the standard keys back. When another command has such a key now, Reset Selection takes it from that command, and the
dialog says so. Changes are kept at once, and the tooltips show them. "Assigned to" also names
the menu commands and the first keys of two-key shortcuts, such as Cmd+T. The keys that are always menu
commands (Cmd+W, Cmd+S…) cannot be assigned, also not as the second key. Esc cannot be the second key: it cancels the first one. The first key of a shortcut needs Cmd or Control, or it is
a function key: a letter alone types, also with Option. The second key can be a letter alone. A key that starts two-key shortcuts,
such as Cmd+T, cannot be a shortcut alone, and a shortcut with one key cannot start others. Tab and Shift+Tab leave the key field;
Reset Selection brings a standard shortcut with Tab back. Esc closes the dialog, but in the key field it is a key: press Tab first.
The Style and Size menus keep their own keys after a Remove.
A key with a letter goes with the letter when you change the keyboard layout. Version 0.2.1 kept the place of the key:
the first editor window of a newer version takes the letter that this key has on the layout in use at that time.

Format > Color > Edit Color Menu… changes the Color menu: reorder (Up, Down), add (New…), rename or
recolor (Edit…), Remove, and Set as default (the color new equations type in); Default Settings
brings back the standard menu and black.

The Matrix dialog (Control+M, N and Format > Matrix > Change Matrix) sets the rows, the columns,
the column alignment (Left, Center, Right, At =, At .), the row alignment (Top, Baseline, Bottom),
Equal column widths and Equal row heights. A click between two cells in its preview adds a partition
line there; more clicks make it dashed, dotted, then none. "Clear all lines" removes them all. The
line width is Define Spacing > Matrix line thickness.
In Change Matrix, "Mixed" says that the columns (or the rows) do not have the same alignment. Leave it, and each
keeps its own. One use of the dialog is one Undo step.

Format > Align At = lines up the lines of a pile (or the cells of a matrix column) at their first
relation symbol (=, <, ≤…, not one inside a template); Align At . at their first decimal point. A
line without one ends at the alignment point. Format > Align At Top / Center / Bottom puts the
first line, the middle, or the last line of the pile or matrix on the baseline; the menu marks the
current one.

Format > Line Spacing… sets the spacing of the pile line with the insertion point (from the line
above; in, cm, pt, pi or % of Full, also typed after the number, as in 18 pt; Default Settings is 150%). It is on only when the insertion
point is in a pile line (start one with Return). Format > Fence Alignment… sets how the
selected fence (or the one around the insertion point) lines up: centered on the math axis (the
default), fitted to its contents, or fitted and then centered; it also sets the default for new
fences. Cmd+Shift+A goes to the next one. Format > Inline Equation (on by default) only changes the
MathML `display` mode. Cmd+arrow keys nudge the selection one pixel at the current zoom; Format >
Reset Nudge puts it back. Nudges are not in LaTeX or MathML.

Format > Color colors the selection (characters, and the lines and signs of its templates), or the
characters you type next and the templates you insert next. That color stays until you choose another one,
also after a click, in the next slot and after an Undo. If you did not choose one, new text gets the color of
what is on its left, or of its template. Black, Red, Green, Blue, Cyan, Magenta
and Yellow are in the menu; Other… picks any color. The status bar shows the color of the selection, or the
color for new text (a swatch and its name). The color is kept in the PDF picture, in Copy as LaTeX
(`{\color[RGB]{255,0,0}x}`, needs the xcolor package) and in Copy as MathML (`mathcolor`); the
Pages equation dialog gets no color.

## Hebrew and Arabic text

Choose Style > Text (Shift+Cmd+E) and type the words. The letters go from right to left, and Arabic
letters join. The equation itself stays left to right, as in MathType.

- Spaces, digits, punctuation and Latin words in Text style are part of the text and go in their usual
  order in it. A template, a MathType space or a character in Math style ends the text: what comes after
  it is at the right.
- The first letter gives the direction of the text. In text that starts with a Latin letter, the Hebrew
  words in it go from right to left, and the text goes on to the right.
- A space at the end, and a comma, a colon or an operator such as = at the end, are at the right of the
  text, before the next part of the equation. A full stop stays with the text, at its left.
- The arrow keys go through the letters in the order in which you typed them. So Right goes to the left
  in a Hebrew word. Shift with the arrow keys selects in the same order. A selection that has a part of the
  text and something next to it can show as two pieces.
- The insertion point shows where the next character goes. After a Hebrew word that is at the left end of the
  word, for the next letter of it. In the Math style (Shift+Cmd+=) it is at the right of the word, where the
  next math goes. In text with Hebrew and Latin words it follows the keyboard layout.

Copy as LaTeX and MathML gives the text in the order in which you typed it.

## More than one line

Return starts a new line, also in a slot of a template. Delete at the start of a line joins it to the line above.
A click goes to the nearest line: at the right of a line, to its end.

To write something beside all the lines, as in two lines and then = c, use the keys: Right (or Tab) at the end of the
last line goes to the place after the lines, and Left (or Shift+Tab) at the start of the first line to the place before
them. The insertion point is then as tall as all the lines. The opposite arrow key goes back into the lines. When
something is there, a click on it goes there too. In a slot of a template that has only the lines, these keys leave
the slot.

## Select

Drag the mouse over a part of the equation, or hold Shift and press the arrow keys. A selection is in one slot:
when it goes into a template, or out of one, it takes the whole template. Shift+click extends the selection to
the click. A double-click, or Shift+Cmd+S, selects the slot. Edit > Select All (Cmd+A) selects the whole equation.

Style, Size, Color, Cut, Copy and the nudge keys work on the selection. A template that you insert goes
around it. The app cannot select a part of a template, such as the sign of a sum, and cannot move a selection
with the mouse.

## Cut, Copy and Paste

Edit > Copy (Cmd+C) puts the selection on the clipboard as an equation, or the whole equation when nothing is
selected. Edit > Cut (Cmd+X) also removes the selection. Edit > Paste (Cmd+V) puts in, at the insertion point:

- an equation copied from the editor, an equation picture copied from Pages, or LaTeX or MathML
  copied with "Include equation data" (Cut and Copy Preferences): the equation itself. In an empty editor
  it keeps its own styles, sizes and spacing; in an equation it gets those of that equation;
- other text with TeX markup (a backslash, `^`, `_` or `{`), when Workspace Preferences > "Allow
  TeX language entry from the keyboard" is on: read as TeX, so `\frac{a}{b}` becomes a fraction;
- any other text, and TeX with that option off: its characters, one by one (spaces are dropped). A letter with a
  mark, such as x̄ or v⃗, gets the mark of the Embellishments palette.

A flag, or an emoji with a skin tone, comes apart into its parts, one character each.

Paste is on when the clipboard has text or a PDF. If the editor cannot use the content, such as a PDF
that is not an equation, Paste beeps and changes nothing. For an equation from a newer version of the app the
status bar says that it is not pasted.

If the copy is from your iPhone or another device, Paste waits until its content is on this Mac, up to 3
seconds. The status bar shows this. Do not type or click in that time: the editor then does not paste.
When the status bar says "Not pasted", press Cmd+V again.

## Copy as LaTeX or MathML

Edit > Copy as LaTeX puts the equation on the clipboard as LaTeX text, for example
`x^{2}+\frac{1}{2}`. Edit > Copy as MathML puts it there as MathML. With a selection, both take only the
selection. ℝ, 𝔼 and the other double-struck capitals are written as
`\mathbb{R}` ... (needs the amssymb package, as `\backprime` does). A letter with one accent is a command in math, such as `\bar{y}` for ȳ, and the
letter itself in Text style. A bold small Greek letter or symbol is `\boldsymbol{}` (needs the
amsmath package). A mark from the Embellishments palette is around its character: `\vec{\mathbf{v}}`, and for a
repeating decimal `0.\bar{3}`. Every toolbar symbol is written as a command, not raw
Unicode; a few (▭ ▱ ⋰ ⤡ ⤢ ↵ and the arrow-over-short-arrow forms) use unicode-math names, so they need
XeLaTeX/LuaLaTeX with unicode-math, or the stix2 package. A matrix with a column that is not centered, and a
pile, are written as `\begin{array}{lc}...` (MathML: `<mtable columnalign="left center">`) so
Format > Align is kept. Align At = / . is a split `r@{}l` column (MathML: a right / left column pair
with no space between), Align At Top / Bottom is `array[t]` / `array[b]` (MathML `align="baseline 1"`
/ `"baseline -1"`). The matrix row alignment is kept in MathML (`rowalign`) only. Partition lines are `|` and
`\hline` (dashed and dotted are solid in LaTeX; MathML `columnlines` / `rowlines`, dotted as
dashed); equal widths and heights are MathML `equalcolumns` / `equalrows` only. Each palette item has its own LaTeX: a partial box is an array with rules
(`\begin{array}{|c}\hline x\end{array}`), the horizontal strike is `\hcancel` (hcancel package), ∙
is `\vysmblkcircle` and • `\bullet`, and a long arrow over a short one is a `\substack`.

On the command line: `mtr latex eq.json` and `mtr mathml eq.json`. Both also read an equation PDF
made by the app.

## Insert as a Pages equation

File > Insert as Pages Equation (LaTeX) is a fallback. It closes the editor and puts the equation
into Pages as a native Pages equation (the kind from Insert > Equation). It works only when you
opened the editor with Cmd+E from Pages. Pages owns that equation: edit it with Pages, not with
Cmd+E.

## Shortcuts

The shortcuts follow the keyboard layout, as the menus of macOS do:

- The letter counts, not the place of the key: on Dvorak, Cmd+F is the key that types f. The same for
  Cmd+E in Pages.
- On a layout with no Latin letters (Hebrew, Russian, Greek), use the Latin letter or sign of the key, for
  the second key too: Cmd+T, then the N key.
- If a character needs Option, hold Option too. On a German keyboard, `[` is Option+5, so Cmd+Option+5 gives
  brackets. The key at the place of `[` on a U.S. keyboard (Cmd+Ü) does the same.
- Cmd+Q, W, S, X, C, V, Z, Y, A, H and M are always the menu commands.

| Keys | What it does |
|---|---|
| Cmd+E (in Pages) | Open the editor, or edit the selected equation |
| Cmd+W | Close and Return to Pages |
| Cmd+S | Update: put the equation in, keep editing |
| Cmd+1, Cmd+2, Cmd+4, Cmd+8 | Zoom 100%, 200%, 400%, 800% |
| Cmd+Z; Cmd+Y (or Shift+Cmd+Z) | Undo; Redo |
| Cmd+C | Copy the selection as a picture, or the whole equation when nothing is selected |
| Cmd+F | Fraction |
| Cmd+T, then Shift+F | Reduced fraction |
| Cmd+/ | Diagonal fraction |
| Cmd+T, then Control+/ | Slash fraction |
| Cmd+R | Square root |
| Cmd+T, then N | Nth root |
| Cmd+E (in the editor) | Superscript |
| Cmd+L | Subscript |
| Cmd+J | Subscript and superscript |
| Cmd+9, Cmd+[, Cmd+{ | Parentheses, brackets, braces |
| Cmd+T, then \| | Absolute value |
| Cmd+G, then a letter | Greek letter (Cmd+G, A gives α) |
| Cmd+B, Cmd+U, Option+Cmd+U, then a key | One character in Vector-Matrix (bold), User 1 or User 2 style |
| Cmd+K, then a key | Symbols: I ∞, , ≤, . ≥, + ≠, ~ ≈, = ≡, E ∈, Shift+E ∉, C ⊂, S ⊃, U ∪, X ∩, O ∅, D ∂, T ×, arrows → ← ↑ ↓ (Shift: ⇒ ⇐ ⇑ ⇓, Option: ↔ ↕), Tab ↦; 0-4 spaces |
| Shift+Cmd+K, then a key | = ±, + ∓, / ÷, . ⋅, 8 •, < ⟨, > ⟩, A ∀, E ∃, N ¬, T ∴, B ∵, 7 ∧, \ ∨, P ⊥, \| ∥, D °, Shift+A ∠ |
| Cmd+D, then a capital | Blackboard bold: Shift+R ℝ, Shift+Z ℤ, Shift+C ℂ, Shift+Q ℚ, Shift+N ℕ |
| Tab, Shift+Tab | Next or previous slot of the current template; from its last (first) slot, out to just after (before) the template. In the top slot: into the next (previous) template, and from the end around to the first slot (Shift+Tab: the last). |
| Return | New line (see [More than one line](#more-than-one-line)) |
| Arrow keys | Move the caret. Left and Right go through a template's slots in screen order (a root's index before its radicand, a sum's limits before the summand) and leave the template after the last one. |
| Shift+arrow keys | Select. Shift+Home and Shift+End: to the start or the end of the slot. |
| Shift+Cmd+S, or a double-click | Select the slot |
| Shift+Cmd+Left, Shift+Cmd+Right | Move over a template, not into it |
| Option+Left, Option+Right | Move over a run of letters, a number or one other item (with Shift: select it) |
| Option+Delete, Cmd+Delete | Delete the word before the caret; all before it in the slot |
| Shift+Cmd+E | Text style |
| Shift+Cmd+F | Function style |
| Shift+Cmd+= | Math style (automatic) |

In the Math style the - key types a minus sign (−), with space around it as for +. In the Text
style it types a hyphen. Equations saved before this change keep their hyphen in the file, but
the editor draws it as a minus and the exports write it as one.

The ' key types a prime on the letter before it: f′, and f″ with two. It is the same prime as from the Embellishments
palette and from TeX entry. Backspace takes one prime at a time, and then the letter. In the Text and User styles, and in
a font from Style > Other…, the ' key types an apostrophe. A curly ’ after a letter, as in text from Pages, is a prime
too, and ” is two.

## Known limits

- A double-click on an equation in Pages does not open it. Click it once and press Cmd+E.
- The equation stays 12 pt. It does not follow the size of the text around it.
- Pages must show English menus and labels. The app finds the Baseline Shift field, the
  Insert > Equation dialog and its Insert button by their English names.
- Only Pages gets Cmd+E. Other apps keep their own Cmd+E. In other apps, choose New Equation in
  the menu bar icon, close the editor and paste.
- The app cannot edit a native Pages equation (the fallback).
- If Pages does not take the LaTeX of Insert as Pages Equation in time, the equation comes back to
  the editor and Pages' Insert Equation dialog can stay open. The LaTeX stays on the clipboard until
  Pages has handled it. Choose Cancel in that dialog, then try again.
- If Pages is too busy to answer the Insert button of that dialog, the app waits up to about 13 s,
  then cancels Pages' Insert Equation dialog and shows "The equation may not be in the
  document". Pages can still put the native equation in after that. Look at the text before
  you close the editor again: if the equation is there, close the editor with the equation
  cleared (select all, Delete), else closing puts it in a second time, as a picture (#256).
- Cmd+Z in Pages takes three steps to undo an insert: the first undoes the baseline (the equation
  moves up), the second removes the equation, the third removes two invisible characters. The app
  puts these in first and the equation over them: in an empty line Pages would else take the
  paragraph style from the pasted equation. After raised or shifted text there is one more step
  ("Undo Default Script"): the app clears that shift for the equation. To undo a close on an equation
  that you clicked takes four steps, and three for one that you selected as text. Pages records each as
  its own edit, and the app cannot group them.
- When you use the mouse or go to another app in the moment before the equation goes in, the app
  stops with a message (MTR-305, MTR-308), and these two invisible characters can stay in the text. The
  next close of the editor takes them out if the insertion point is directly after them, and Edit > Undo
  in Pages does it too. They normally change nothing that you see, but a line can break there.
- Put a space between an equation and a Latin letter that you type directly after it in a right-to-left
  paragraph. Without it, Pages draws the two on top of each other. The text itself is in the right order. Pages draws it so when a zero-width space follows a picture, the same with a
  picture pasted by hand, without this app. The app needs the zero-width space (see the next
  item), and no other invisible character avoids it: Pages draws the same overlap with U+200D
  and U+FEFF, and removes U+2060 and U+200F (#398).
- An invisible zero-width space follows each equation. It keeps text typed after the equation
  on the line's baseline. Moving past the equation with the arrow keys takes one extra press.
- Text typed directly after an equation, in the gap before its invisible marker, takes the
  equation's baseline shift and sits too low. The gap is one Left from after the equation, or
  where the caret lands after Redo and Right. Move one more step right before you type. Or
  select the text and choose Format > Font > Baseline > Use Default; if it still sits low, set
  Baseline Shift to 0 pt in Format > Text > More Text Options. Pages gives typed text the
  attributes of the character before the caret, and the app cannot change that (#147).
- If you press Cmd+E while a Close and Return is still putting an equation in, and then go to
  another app before the editor opens, the editor does not open. Press Cmd+E again in Pages.
  During the insert, the app takes a moment to handle the key. When another app comes to the
  front first, the app turns Cmd+E back over to the other apps, and the press still waiting is
  dropped. If it did open, the editor would take the front from the app you chose (#236).

## Help and bug reports

Help (in the editor's menu bar and in the menu-bar icon's menu, also with the editor closed):

| Item | What it does |
|---|---|
| MathType Revival Help | Shows this guide in a window. It ships inside the app and works offline; "This guide online" at the top opens the web page. |
| Report a Bug… | Opens a form: say what happened, and add your email if you want a reply (it is not made public). The form shows the diagnostics that go with the report, and you can change them. Nothing is sent until you press Send. Then the app says "Thank you. Report #N was sent." Without a connection it keeps the report and says "Your report will be sent when you are online."; it sends it at the next launch or within 30 minutes. If the report is not accepted then, the menu of the menu bar icon shows "A Report Was Not Accepted…". That item, and Report a Bug…, open the form with its text; Cancel deletes it. If it cannot save the report either, for example with a full disk, the form stays with your text and says so; also when the report is not accepted. |
| Copy Diagnostics… | Shows the diagnostics text, which you can change, and copies it. It has the versions, the signature, Accessibility, the Cmd+E state, the last error reference, the fast insert state, the crash and hang reports that macOS gave the app (time, version and numbers), the last 20 flows and the last 10 errors (with their MTR-### references) from the diagnostics file in `~/Library/Logs/MathType Revival/`, and the app's last 400 log lines. It has no equation, document, clipboard or settings content; the home folder shows as `~` and the user and host names are taken out. |
| Version 0.3.2 | Only in the menu-bar icon's menu: the version that runs. Click it to copy the text. A build that is not a release also shows its commit, for example `Version 0.3.2 (dev 72f6a48)`. About shows the same text. |

The app's log: Console app, filter `subsystem:dev.barazany.mathtyperevival`, or in Terminal
`log stream --predicate 'subsystem == "dev.barazany.mathtyperevival"'`. After a crash, macOS gives the
app a report at the next launch or later; Copy Diagnostics then shows it. macOS keeps its own crash reports in
`~/Library/Logs/DiagnosticReports/` (files that start with `MathTypeRevival`).
