# Architecture

The app is one Swift package (`Package.swift`) with five libraries and two programs. It has no
third-party dependencies.

## Module map

```
MathTypeRevival (app)
  -> PagesBridge
       -> EditorUI
            -> MathExport
                 -> MathLayout
                      -> MathCore

mtr (CLI)
  -> MathExport -> MathLayout -> MathCore
```

An arrow means "depends on". A module uses only modules below it, never one above. The exact
lists are in `Package.swift`.

| Module | Folder | What it does |
|---|---|---|
| MathCore | `Sources/MathCore` | The equation model (`Equation`, `Slot`, `Item`, `Template`), the cursor, the edit commands, styles and sizes, and the versioned JSON codec (`Codec.swift`). No AppKit. |
| MathLayout | `Sources/MathLayout` | Lays out an equation into boxes and draws them. Reads the OpenType MATH table of STIX Two Math (`MathTable/`). `FontTable.swift` and `EquationTables.swift` are the only places that name fonts; the second gives the layout for the styles, sizes and spacing of an equation. `RightToLeft.swift` lays out Hebrew and Arabic text as a line. One renderer draws the screen, the PDF and the PNG. |
| MathExport | `Sources/MathExport` | PDF with the equation data inside (`PDFExport.swift`, `Payload.swift`), PNG, LaTeX, MathML, the LaTeX for the Pages equation dialog, and the TeX reader. |
| EditorUI | `Sources/EditorUI` | The editor window, the equation view, menus, palettes, dialogs, preferences and key bindings. `EquationHost` says where an equation comes from and goes to. |
| PagesBridge | `Sources/PagesBridge` | Everything that talks to Pages: the Cmd+E hot key, key events, Accessibility (AX) calls, the clipboard snapshot, the baseline shift and the native-equation fallback. `PagesHost` is the `EquationHost` for Pages. |
| MathTypeRevival | `Sources/MathTypeRevival` | The app: `AppDelegate` wires the status menu, the hot key and the editor together. It asks macOS through `AppSystem`, which the tests replace (`AppLifeTests` in `PagesBridgeTests`). |
| mtr | `Sources/mtr` | A command-line tool: `render`, `dump`, `latex`, `mathml`. Run `swift run mtr --help`. |

## Data flow: a new equation

```
Pages has the front, user presses Cmd+E
  |  HotKey (Carbon RegisterEventHotKey; registered only while Pages is in front)
  v
PagesHost reads the selection (Cmd+C), PagesSelection looks for our PDF on the pasteboard
  |  nothing found -> empty editor, with a hint when Pages has no insertion point (InsertionPoint)
  v
EditorUI: the user builds the equation (MathCore edits, MathLayout draws)
  |  Cmd+W (Close and Return) or Cmd+S (Update)
  v
MathExport: PDFWriter makes a one-page PDF with the equation data (MTRV1 payload)
  |
  v
PagesHost commit: a new equation at a caret goes in with no selection (see below). Else:
  two invisible characters as plain text (the mark), Cmd+V in Pages, select them,
  look at them with Cmd+C. RTFD with the PDF + a zero-width space on the pasteboard, Cmd+V over them,
  select the picture, look at it with Cmd+C, set Baseline Shift through AX, caret after it
  |  KeyboardHold keeps the user's key presses from the Cmd+W or Cmd+S on and types them after it
  |  (it keeps new ones too until none waits and its own last key has passed the event tap)
  v
ClipboardLoan puts the user's clipboard back after each look, as soon as Pages' copy is read (it has
  no mark for clipboard managers), and at the end, once Pages has handled the Cmd+V (a posted key
  cannot be taken back: a late one pastes what is on the pasteboard then). At a quit of the app
  it waits 5 s for Pages at most
```

An editor of New Equation has a `StandaloneHost`: its close puts the equation on the clipboard. A Cmd+E in Pages gives
that editor a `PagesHost` for a new equation that leaves what is selected (`changeHost`, #613).

## Data flow: edit again

1. The user clicks an equation in Pages and presses Cmd+E.
2. `PagesHost` sends Cmd+C. Pages puts the original PDF bytes on the pasteboard under its own
   types (`PagesSelection.swift` lists them).
3. `PDFReader` reads the payload back (see [payload-format.md](payload-format.md)) and the
   editor opens with that equation. The read accepts only what step 4 can replace: a clicked picture, or
   a text selection with that one picture (`Copied.isEquation`). For two selected objects, or a floating
   picture, Pages copies the PDF and no text: Cmd+E then opens no editor and says why (MTR-304).
   In a table cell a double-click on an equation selects only the U+200B after it (#610). When the copy has only
   invisible characters of the app, it looks at what is before them with Shift+Left and Cmd+C: an equation is
   opened, anything else gets its selection back, and the close goes after it. Undo of an insert directly after
   another equation can select the mark again: Cmd+E then opens that equation. Any other Cmd+E sends one Cmd+C, as before.
4. On close, the commit reads the selection again with Cmd+C and replaces the picture only when it
   is still the selection: the user can click in Pages while the editor is open. One exception:
   with Fast Insert, when the editor had the keyboard all the time and Pages' menus show that an
   object is selected and not text, the commit deletes the clicked picture without the Cmd+C.

## The mark before the paste

When rich text goes into a paragraph with no character, Pages takes the paragraph style from it: a new
style "Default", Helvetica 12, for the paragraph and all that the user types there (#554). A font in
the RTFD does not change that, and Paste and Match Style throws the picture away. Plain text changes nothing,
and rich text changes nothing when the paragraph has a character. No menu item and no Accessibility value
tells an empty paragraph. So each paste at a caret goes over a mark, `PagesHost.mark`: two U+200B, pasted
as plain text. Nobody sees them. They have the direction of the text around them, so Shift+Left selects
exactly them also next to a word of another direction (#625).

- Cmd+C must show the mark and nothing else. Only then the equation goes over it.
- Pages draws a picture over a Hebrew or Arabic word that is directly before it in a left-to-right line (#630). A thin
  space (U+200A) between them prevents that; a U+200B does not (measured). With a right-to-left keyboard turned on, the
  app selects one character more with the mark, looks at it, and then selects the mark alone as always. An edit adds no
  space: the one of the insert is still there.
- After the delete of a clicked equation, the same Cmd+C shows if its U+200B follows. There is always
  something to copy, also in an empty document (#555).
- When a step fails while the mark is in, the app takes it out. After a click of the user or a switch
  to another app no key may go out. The next commit goes over that mark when it is still selected, exactly
  as the stop left it: then the equation of the stop is not in. Else it pastes its own mark at the caret,
  and the old one goes too when it is directly before it. There is no search: the equation goes where the
  caret is.
- So a mark can stay in the text in rare cases. Nobody sees it, and it counts as nothing in a selection.
- Two U+200B can also be there from before. When Pages loses the Cmd+V of the mark directly after them, the
  equation goes over those two: no character of the user.
- A paste over a selection has no mark: the selection is in the paragraph.

## An equation with no selection

The mark of above is selected two times, and the picture one time. The user saw that as a flicker: a highlight from the
start of the line, and an equation that jumps down (#673). So an equation goes in without a selection
(`PagesHost.insertWithNoSelection`). Measured in Pages 16.0:

- A paste takes the Baseline Shift of the character before the caret (#149), not that of the caret. Typed text takes
  that of the caret. So a typed character with the shift, directly before the paste, brings it to the picture.
- Edit > Undo names the last action, and that needs no selection. After the paste of a picture it is up to date about
  1 s later, or 0.15 s with `KeySender.Key.forTheMenus`: Cmd+Ctrl+Opt with the 9 of the keypad. Pages looks for that key
  in its menus, finds nothing and does nothing. For a function key, or a key with Control only, it plays the alert
  sound (#676).
- Pages shows a caret directly before a U+200B at the start of the line. So the app does not move the caret (#677).

The steps, all at the caret: a U+200B as plain text (for #554), the shift, a typed character that takes it, the paste of
the picture with its U+200B, a Backspace for that U+200B, which has the shift too, the shift 0, and a typed U+200B. Edit >
Undo proves each step before the next one. The Backspace goes out only after it has named the paste of the picture, and the
caret did not move since. If that name does not come, the commit stops with "may not be in" and deletes nothing.

After a misspelled word, Pages lost the key after a typed U+200B: so the first step is a paste. It also shows how Pages names
a paste, in its language.

An edit does the same. A clicked equation is deleted first. When it is selected as text, the U+200B of the first step goes
over it: a Backspace on that selection takes a space of the user before it too (Pages' smart delete). The invisible
characters around the old one stay: to know that they are ours needs a selection. So each edit adds two or three.

The typed character is a U+200B. With a right-to-left keyboard turned on it is the thin space of #630: a look at the word
before needs a selection.

### The format of Pages

In Pages 16.0 an equation goes in with one paste (#682, `PagesNativeCopy`). Pages needs 0.15 s for a picture in RTFD and
0.05 s for its own clipboard format, and that format has the Baseline Shift. So the steps above are only for the other
versions of Pages, and after a refusal.

- The keys: a typed invisible character, then Cmd+V. In a paragraph with no character the paste alone changes the paragraph
  style to Body, and after the typed character it does not. Edit > Undo with the name of a paste proves both. Cmd+Z takes
  two steps to undo an insert. The loss of a key after a misspelled word, as above, did not occur with Cmd+V
  after ten such words.
- The data: `com.apple.iWork.TSPNativeData` is a list of objects (a length, a header with the id and the type, a protobuf
  message), `TSPNativeMetadata` names each file with its SHA-1 and size, and `TSPData.24` is the PDF. The names of the empty
  `pasteboardState` types say what is in the copy: without them Pages pastes nothing.
- `PagesNativeCopy` has a copy that Pages made, of a picture and a U+200B. It replaces the shift, the width, the height and
  the SHA-1, each with the same length. A copy made from parts, with no table of paragraph styles, crashed Pages.
- To test a new version of Pages: an empty Heading line, bold text, a Hebrew line, a table cell, an edit, a save and a
  reopen. Then add it to `PagesNativeCopy.isTested`.

The way with the mark stays for each other case: a mark of a commit that stopped, a descent that is not a whole number of
points, a paste of the user just before (the name does not change then), and a Pages whose Edit > Undo the app cannot read.

## The rule for the keys

`PagesHost.sendToPages` is the only place that sends a key of a commit. A key that deletes,
replaces or pastes, and each Baseline Shift step, needs a proof from the same commit:

- What is selected: a Cmd+C that Pages answered. The answer also shows that Pages has handled all
  keys before it. After the delete of a clicked picture the menus can show the old picture for about a
  second more, or for 0.3 s when `forTheMenus` follows, a key that does nothing. The commit goes on when they
  show a caret. When they show no caret (it was a floating picture), it stops. The same key follows a paste
  over a selection. An empty close sends Shift+Right and Cmd+C at once: text in the answer shows that the
  picture is gone.
- What kind of selection there is: two items in Pages' menus, read through Accessibility, with Pages
  in front before and after the look. In the background all menu items are off, so there the
  answer says nothing.

  | Selected | Edit > Copy | Insert > Line Break |
  |---|---|---|
  | Text | on | on |
  | A caret in the text | off | on |
  | A clicked picture | on | off |
  | Nothing | off | off |

- That nothing changed since: Pages is still in front, and there was no mouse press outside our own
  windows (`MousePresses`). An event tap that only listens is up during a commit and sees each press
  within 4 ms. The press that started the commit is older than the commit and does not count. With
  no tap, the button state at each look counts. With a button down, Pages keeps the keys for later or
  throws them away: a commit starts only with no button down.

The keys follow the keyboard layout in use, and `KeyLayout` is the one place that knows it. macOS has only
key codes for a sent key, the hot key and the event tap, so each of them asks it for the key of a letter
(`commandKey`). When the layout changes, the hot key goes to its new key first, and then the tap knows of
the change. The old hot key stays until no commit runs. A key with Control has its own string where the
layout cannot type the letter (Hebrew).

A commit sends its first key only when Pages has handled the keys of the commit before it. There is no
fixed pause between its keys. One comes after the last key: nothing shows that Pages has handled that
one, and the keys that the user typed come next.

Without a proof the commit stops with a message, and the next close looks again. If it cannot find the
equation of a commit that stopped, it says so one time and pastes nothing (MTR-404). The close after
that replaces the equation if the user clicked it, else it puts the equation in at the caret.

An error says only what happened. What the user can do next comes from the host's own state
(`PagesHost.nextClose`), and `CommitAlert` puts the two together. `WhatTheMessageSaysTests` stops a
commit at each key, reads the alert and does what it says.

The app cannot take a key back. When the user presses the mouse button in the moment between
one key and Pages' work on it, that one key can still go to the wrong place.

When a new equation starts with text selected in Pages, the paste replaces that text, as any
paste does. This is only for the first try of an editor. After a commit that stopped, for any reason, a
selection is kept: the equation goes in after it.

When a commit stops after it deleted the old equation, the user can bring that one back with Edit >
Undo. So the next close looks for the old equation, selected or directly before the caret, and
replaces it. If it is not there, the new one goes in at the caret.

## The fallback: a native Pages equation

File > Insert as Pages Equation (LaTeX) uses `PagesLaTeX` (MathExport) for the subset of LaTeX
that Pages accepts, and `PagesEquationDialog` (PagesBridge) to open Insert > Equation, fill in
the text and press Insert. The dialog and the controls are found by their English titles.

## Where to start reading

- A new template: `Template.swift` (MathCore), its layout in `MathLayout`, its exports in
  `MathExport`, its palette item in `EditorUI/Palettes`.
- A new shortcut: `EditorUI/Keys/KeyBindings.swift` (the table) and `EditorCommand.swift`.
- A Pages problem: `PagesBridge/PagesHost.swift` (its header comment explains the commit steps).

Design notes and the MathType 6 behavior that the app copies: [spec.md](spec.md) and
[reference/mathtype6-mac-ui.md](reference/mathtype6-mac-ui.md). Older plans and test results:
[archive/](archive).
