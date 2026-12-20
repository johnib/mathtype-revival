# Phase 2 plan: structure equation editor

Status: draft, waits for owner approval (issue #3).

## Facts that drive the plan (checked 2026-12-20)
- Xcode 27.3 is installed (Swift 6.4.4). The project stays a Swift Package that builds from the CLI. Xcode adds Accessibility Inspector, XCTest/XCUITest and Instruments.
- System fonts: Times.ttc, Symbol.ttf, STIXTwoMath.otf, STIXTwoText*.ttf.
- STIX Two is SIL OFL 1.1 and has an OpenType MATH table. It can ship with the app with its license file.
- The Phase 1 PDF metadata method (Info dict + XMP) works.

## 1. Project layout (SwiftPM, CLI only)
```
Package.swift            macOS 15+, swift-tools 6.0
Sources/MathCore/        model, cursor, edit commands, undo, JSON codec
Sources/MathLayout/      CoreText metrics, MATH table reader, box layout, renderer
Sources/MathExport/      PDF writer + reader (Info + XMP), LaTeX, MathML
Sources/EditorUI/        AppKit: equation view, palettes, status bar, menus, key sequences
Sources/MathTypeRevival/ app: menu bar item, window, EquationHost seam
Sources/mtr/             CLI: mtr render eq.json out.pdf|png, mtr dump in.pdf
Resources/Fonts/         STIXTwoMath-Regular.otf + OFL.txt
Tests/*Tests/ + Tests/Golden/*.png
scripts/bundle.sh        release build, .app bundle (LSUIElement), ad-hoc sign
```
- Build `swift build`. Test `swift test`. Run `scripts/bundle.sh && open build/<App>.app`.
- Phase 3 seam: `protocol EquationHost { returnTitle; load() -> Equation?; commit(EquationPDF) }`. Phase 2 has `StandaloneHost` (puts RTFD + PDF on the pasteboard). Phase 3 adds `PagesHost`.

## 2. Data model (MathCore, value types, Codable)
- `Slot { items; sizeRole; lines? }` (a slot with lines is a pile).
- `Item = char | template | space`. `Char { scalar; style?; size?; embellishments }`.
- `Template { kind; variant; slots }`: fraction, scripts, roots, fences, big operators, bars, labeled arrows, matrix.
- `Style` and `Size` tables with the spec defaults. Math auto style: letters Variable, digits Number, function names Function.
- Cursor = slot path + index. A selection stays in one slot; it grows to a full template at a template edge.
- Tab / Shift+Tab: depth-first slot order, a pure function.
- Undo: snapshot per command, typed text coalesced.

## 3. Layout and rendering (MathLayout)
- Box model with width, ascent, descent, glyph runs, rules, paths, slot frames.
- CoreText runs per style. Lower case Greek italic through a skew matrix.
- `Spacing` table in % of full size (Define Spacing values), to check against the reference machine.
- Stretchy fences, radicals, integrals, big operators from the MATH table (own small parser).
- One renderer for screen, PDF, PNG snapshots and palette icons.
- PDF export: baseline at y = descent. Returns `EquationPDF { data, size, descent }`. Payload `MTRV1:<json>` in Info and XMP. Reader uses Info, then XMP.
- Versioned JSON. LaTeX export (needed for the Pages equation fallback). MathML optional.

## 4. Keyboard shortcuts (EditorUI)
- Table `[KeyStroke] -> Command`. Punctuation matches on characters; letters and digits match on keyCode.
- `KeySequenceMatcher` for Cmd+T, Cmd+G, Ctrl/Cmd+M prefixes. Esc or an unknown key cancels. The status bar shows the prefix.
- The matcher runs in `performKeyEquivalent`, before NSMenu. Text input through `NSTextInputClient`.
- Cmd+Space and Cmd+Shift+Space conflict with macOS; make them rebindable.

## 5. Palettes and toolbar
- `PaletteCatalog` lists rows 1–4 in spec order.
- Icons are tiny equations drawn by the renderer. No artwork files.
- Popup grids, hover, tooltips with the shortcut. Tab contents are placeholders until Phase 4.
- Status bar: Style, Size, Zoom, Color. Ruler stub.
- The app is `.accessory`; it changes to `.regular` while the editor is open, so the menus show.

## 6. Test strategy (Swift Testing)
- MathCore: edit commands, Tab order, selection, undo, auto style, JSON round trip.
- MathLayout: metrics with the bundled STIX font, tolerance 0.01 pt; descent equals the deepest box.
- MathExport: Equation → PDF → Equation round trip; mediaBox and descent; Info and XMP present; LaTeX goldens.
- EditorUI: key sequence tests with synthetic NSEvents; no duplicate bindings.
- PNG snapshot tests against goldens (`RECORD=1 swift test` updates them).
- Launch-to-window time test.
- Real tests on this Mac (screenshots, Pages paste) for each milestone. One GitHub issue for each bug.

## 7. Milestones (each one can be shown)
- M0: package, menu bar item, empty window, bundle.sh, one test.
- M1: linear math with auto styles, caret, Backspace. `mtr render` / `mtr dump`.
- M2: fraction, scripts, root, parentheses. Tab, selection, undo.
- M3: all spec shortcuts and sequences. Style and Size menus.
- M4: stretchy fences and radicals, sums, integrals, matrices, piles, embellishments.
- M5: palette rows, small bar, tabbed bar, status bar.
- M6: Define Spacing, Styles, Sizes dialogs; zoom; color.
- M7: StandaloneHost copy (RTFD + PDF), manual paste into Pages, LaTeX copy, < 1 s check.

## 8. Risks and open questions
- Embedding Times and Symbol subsets in a PDF: license not checked. Offer a free-font option (STIX Two) as a safe default.
- Exact 6.7h values are unknown (spacing, tabs, Control vs Command, Tab end position, size steps). Keep them in tables.
- The MATH table parser is our own code; test it against STIX Two.
- Cmd+Space conflict, non-US keyboard layouts.
- Activation policy change can fail to bring the window to the front; test in M0.
- Times vs Times New Roman metrics; the reported descent must match the PDF box exactly.
- Large payloads: compress into XMP if needed.

## M2 decisions (templates, slots, Tab, selection, undo)
| Item | Decision |
|---|---|
| Slot order | MTEF order: fraction num, den; sub+sup = sub, sup; nth root = radicand, index. This is the Tab order inside a template. |
| Tab / Shift+Tab | Depth-first list of all slots, root first. The caret goes to the end of the next / previous slot and wraps around. |
| Left / Right | Walk every insertion point depth-first: into a template's first slot, from slot to slot, out after the template. |
| Up / Down | Numerator and denominator, sub and sup, radicand and index. The view keeps the caret x. |
| Selection | Shift+arrows inside one slot. At a slot edge the selection becomes the whole template in the parent slot. |
| Template with a selection | The selection goes into the first slot. The caret goes to the second slot, or the end of the first if there is one slot. |
| Backspace | A filled template on the left is selected first; the next Backspace deletes it. Backspace at the start of an all-empty template removes it. |
| Undo | One snapshot per edit; typed characters in a row are one step; moves are not steps. |
| Sizes | Scripts, root index and reduced fraction go one size down (Full > Sub > Sub-sub, the floor). Full fraction keeps the size. |
| Layout | STIX Two Math MATH constants at the slot size: fraction shifts, gaps and rule (display style for a Full fraction), axis, sup/sub shifts, radical gaps and degree. Fences and radicals stretch with the MATH variants. Other numbers are in `Spacing` (one table, Phase 4 tunes it). |
| Empty slot | Green dotted box, 55% x 70% of the slot size, in the editor only. PDF and PNG exports do not draw it but keep its space. |
| Insertion point | L shape: bar as tall as the slot, line along the slot bottom as wide as the slot. |
| JSON | Format version 2 (version 1 still reads): `{"template":{"kind":…,"slots":[…]}}`. |
| Test hook | `MathTypeRevival -MTROpenEditorAtLaunch YES` opens the editor at launch, for scripted screen checks. |
