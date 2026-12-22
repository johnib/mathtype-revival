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
| MathLayout | `Sources/MathLayout` | Lays out an equation into boxes and draws them. Reads the OpenType MATH table of STIX Two Math (`MathTable/`). `FontTable.swift` is the only place that names fonts. One renderer draws the screen, the PDF and the PNG. |
| MathExport | `Sources/MathExport` | PDF with the equation data inside (`PDFExport.swift`, `Payload.swift`), PNG, LaTeX, MathML, the LaTeX for the Pages equation dialog, and the TeX reader. |
| EditorUI | `Sources/EditorUI` | The editor window, the equation view, menus, palettes, dialogs, preferences and key bindings. `EquationHost` says where an equation comes from and goes to. |
| PagesBridge | `Sources/PagesBridge` | Everything that talks to Pages: the Cmd+E hot key, key events, Accessibility (AX) calls, the clipboard snapshot, the baseline shift and the native-equation fallback. `PagesHost` is the `EquationHost` for Pages. |
| MathTypeRevival | `Sources/MathTypeRevival` | The app: `AppDelegate` wires the status menu, the hot key and the editor together. |
| mtr | `Sources/mtr` | A command-line tool: `render`, `dump`, `latex`, `mathml`. Run `swift run mtr --help`. |

## Data flow: a new equation

```
Pages has the front, user presses Cmd+E
  |  HotKey (Carbon RegisterEventHotKey; registered only while Pages is in front)
  v
PagesHost reads the selection (Cmd+C), PagesSelection looks for our PDF on the pasteboard
  |  nothing found -> empty editor
  v
EditorUI: the user builds the equation (MathCore edits, MathLayout draws)
  |  Cmd+W (Close and Return) or Cmd+S (Update)
  v
MathExport: PDFWriter makes a one-page PDF with the equation data (MTRV1 payload)
  |
  v
PagesHost commit: RTFD with the PDF + a zero-width space on the pasteboard, Cmd+V in Pages,
  select the picture, set Baseline Shift through AX, caret after it
  |  KeyboardHold keeps the user's key presses from the Cmd+W or Cmd+S on and types them after it
  v
ClipboardLoan puts the user's clipboard back, once Pages has handled the Cmd+V (a posted key
  cannot be taken back: a late one pastes what is on the pasteboard then)
```

## Data flow: edit again

1. The user clicks an equation in Pages and presses Cmd+E.
2. `PagesHost` sends Cmd+C. Pages puts the original PDF bytes on the pasteboard under its own
   types (`PagesSelection.swift` lists them).
3. `PDFReader` reads the payload back (see [payload-format.md](payload-format.md)) and the
   editor opens with that equation.
4. On close, the commit reads the selection again with Cmd+C and replaces the picture only when it
   is still the selection: the user can click in Pages while the editor is open.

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
