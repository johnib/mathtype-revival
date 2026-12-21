# Phase 3 results: the Pages flow

Test date: 2026-12-21. macOS 27.3, Pages (Creator Studio). App signed with the local identity
"MathType Revival Local Signing" (Accessibility allowed). All runs are real runs on screen.

## Flow
```
Pages, Cmd+E
   │  Cmd+C in Pages: our picture selected?
   ├─ yes ─► editor with that equation
   └─ no  ─► empty editor
   ▼
Cmd+W / Cmd+S
   │  RTFD+PDF on the pasteboard, Cmd+V
   │  (picture + U+200B), Left, Shift+Left,
   │  Baseline Shift = -descent,
   │  Right, Right (after the U+200B);
   │  if the paste took a shift, the
   │  U+200B is set to 0 (#149)
   ▼
picture inline, on the baseline;
clipboard put back
```

## Results
| Test | Result |
|---|---|
| Cmd+E in Pages, type, Cmd+W | Works. The picture goes in at the caret, on the baseline; the caret is after it. |
| M2 equation x² + 1/2 (descent 11 pt), insert and edit again | Works. On the baseline both times. |
| Text typed after the picture | Was too low: it took the picture's Baseline Shift (#31). Fixed: the shift is set back to 0 at the caret. |
| Equation with a fractional descent (y+1, 3.6 pt) | Failed: the Baseline Shift field takes whole points (-2.5 reads -3) (#34). Fixed: the PDF descent is rounded up to whole points. |
| Close with an empty equation | Nothing goes in. |
| Fast Insert: editor as a non-activating panel (#144) | Pages stays the active app, so the close makes no activation change and Pages answers AX at once (17-27 ms after the close; ~2.5 s with an activation change). On screen, same 2x2 equation then typing: default 4.37-4.39 s per commit, Fast Insert 1.33-1.47 s, all on the baseline. Typing, Cmd+T and Control+M templates and Cmd+E (superscript) work in the panel; the Cmd+E hot key is off while the panel is key. Things that do not help: with Pages in the background its menu items are disabled, a Baseline Shift set in a background popover does not stick, and a key sent during the stall is handled only after it (Cmd+C: 2553 ms). |
| Commit time over a session (#137) | Was 3.9-4.7 s and grew with each commit. Measured per step: Pages answers no AX call for about 2.5 s after any activation change, also with no MathType Revival involved (a terminal app to Pages: first AX call 2324 ms; Pages to a terminal app: 1553 ms; 1.5 s after the change a call takes 1.26 s, at 2.5 s 0.25 s; Pages idle: under 10 ms). The commit starts right after the editor gives Pages the front, so about 2.5 s of it is that wait. Changed: the reset before the paste is Format > Font > Baseline > Use Default (one menu press, no popover), AX lookups use 0.5 s calls retried (a 2 s call waited the whole timeout), the selection polls reuse the Edit > Copy item, no fixed sleeps. Now 4.16-4.21 s over 6 commits, flat. Our steps after the wait: paste 0.13 s, select 0.22 s, picture shift about 1 s. Raise, Lower and Use Default have no keyboard shortcuts, so the shift cannot be keys only. |
| Five commits in a row, fast (#114) | One picture stayed too high: the shift ran before Pages had handled Shift+Left, so it went on the caret (log `at the caret: 0 pt -> 0 pt`). The same race after Right would reset the picture's own shift. Fixed: before each Baseline Shift step the commit waits until Edit > Copy shows the expected state (enabled: the picture is selected; disabled: a caret); if Right is never handled, the reset is skipped. |
| Format sidebar scrolled down, so the Baseline Shift gear is out of view (#103) | Failed: Pages opens no More Text Options popover for a hidden gear, and after that the gear of that window opens none again, even on a click. The picture stayed too high and the alert said it was not put in. Fixed: the sidebar is scrolled to the top before the press; if the shift still fails, the caret goes after the picture and the alert says the picture is in but its baseline could not be set. A tall 3x3 determinant then went in at -22 pt. |
| File > Update (Cmd+S), more typing, Cmd+W | Works. Update puts the picture in and the editor comes back to the front; the close replaces that picture (one picture in the text). |
| Edit again, caret right after the picture | Was edit again (Shift+Left, Cmd+C). Changed (#123): like MathType, a plain caret gives a new equation; a second picture goes in, the first stays. |
| Edit again, picture clicked (object selection) | The editor opens it (`content-language.resource-*`). Pages ignores a paste over an object selection, so the close sends Delete first, then pastes. Works. |
| Caret after normal text, Cmd+E | An empty editor; Right puts the caret back. |
| An equation from our own Edit > Copy on the clipboard | Was taken as the selection (#35). Fixed: only Pages' own types count. |
| Clipboard | The text on the clipboard is the same after insert and after edit again. |
| Update, then Close and Return (#74) | One picture: the close replaced the Update picture. Clipboard text unchanged. |
| Update, caret moved 2 left in Pages, then close (#79) | The new picture went in at the new caret; no letter lost. |
| Selection: letter + picture, Cmd+E (#78) | Beep, no editor; the text stays. Picture alone: edit again works. |
| Text typed after an equation later (caret back at the paragraph end), and in the next paragraph (#133) | Was too low: the caret took the picture's shift. Fixed: the U+200B stays after the picture with shift 0 (the caret ends after it), and the caret is reset to 0 before the paste. Checked: " XYZ" after Cmd+Up / Cmd+Down, and "Big: done" in a new paragraph, sit on the baseline. |
| Text typed between the picture and its U+200B (#147) | Too low: Pages gives typed text the attributes of the character before the caret, and that is the picture with its shift. No structure was found that avoids it. (1) An inline image has no offset: Arrange > Position X/Y is empty and disabled for "Inline with Text". (2) A combining grapheme joiner (U+034F) after the picture makes picture + joiner one character for the caret (no stop between them), but text typed after them still takes the picture's shift, even with the joiner pasted at shift 0. (3) A picture pasted alone stays selected as an object and does not take the caret's shift. (4) Pages ignores a baseline offset in the pasted RTFD (#96). Kept as a known limit (user guide). |
| A stray shift before the caret spreads into the next equation (#149) | The paste takes the attributes of the character before the caret, not the caret's typing attributes: with text at -7 pt before the caret, the picture came in at -7 pt after Use Default, and also after 0 in the Baseline Shift field. So the reset before the paste did nothing, and the U+200B also came in at -7, then the text after it and the next equation. Changed: no reset before the paste; the picture's shift step reads what the paste brought, and if it is not 0, Right, Shift+Right selects the U+200B and sets 0. Checked with single steps: text typed after then reads 0 pt. No extra step in the common case. |
| Cmd+Z after an insert (#134) | Was 3 undos (shift, U+200B Backspace, paste). Now 2: undo 1 takes the shift back (the picture moves up), undo 2 removes the picture; Redo twice puts it back on the baseline. The paste and the Baseline Shift are two Pages edits; no way found to group them (Pages ignores a baseline offset in the pasted RTFD: a test picture with NSBaselineOffset -8 sat on the baseline). Later: 3 undos, because the commit now sets Format > Font > Baseline > Use Default before Lower, and Pages records it as its own step ("Undo Default Script") (#226). The user guide has the current count. |
| Edit again on a clicked picture, Pages just back in front (#132) | Was a floating copy: the Cmd+C check took 1.2-1.3 s and timed out at 1 s. Fixed: up to 3 s, and no paste without an answer. Checked: replaced inline, image count unchanged. The same wait for the check after Update (a second picture went in next to the first before). |
| Cmd+E in TextEdit | TextEdit keeps it; our editor does not open. |
| `open` on the running app | A new editor opens (#25). |
| Editor from the status menu or a reopen | The File menu says "Close and Return"; the close copies the equation (RTFD + PDF). |
| App not trusted for Accessibility (an ad-hoc copy) | Cmd+E shows an alert with "Open System Settings". On macOS 27.3 the link opens Privacy & Security > System & App Protection Override, where the app is listed. |
| Two running copies | Each one registered Cmd+E; the last one won (#47). Fixed: a second launch hands over (reopen) and quits. |

## Fonts, sizes and line spacing (#2)
Body text "Ag y", then the equation y+1, then "gy". Fonts Helvetica Neue, Times New Roman and
Georgia at 10, 12 and 24 pt; line spacing 1.0, then 1.5 for the whole text.

| | 10 pt | 12 pt | 24 pt |
|---|---|---|---|
| Helvetica Neue | baseline ✓ | baseline ✓ | baseline ✓ |
| Times New Roman | baseline ✓ | baseline ✓ | baseline ✓ |
| Georgia | baseline ✓ | baseline ✓ | baseline ✓ |

Line spacing 1.5 gives the same result: every equation sits on its line's baseline. The Baseline
Shift is relative to the line's baseline, so the font, size and spacing do not change it.

Size decision: match MathType. MathType inserted the equation at its own size (Size > Full, 12 pt
by default) and did not scale it to the body text. We do the same, so the picture is 12 pt in a
10 pt or 24 pt paragraph. Scaling to the body size can be a later preference.

## Decisions
- Edit again only for a selected picture (clicked, or selected as text). A plain caret, even
  right after one of ours, opens a new equation (#123, as in MathType).
- If the selection is not one of our equations, the editor opens empty and the insert replaces the
  selection, like any paste.
- After File > Update, the next commit replaces the picture just put in: Shift+Left, then Cmd+C
  must give that picture back. If the caret moved in Pages in between, Right puts it back and
  the commit goes in at the caret (#79). Pages' AX gives no text caret (the focused element is
  an AXScrollArea with no text attributes), so the check uses the copy.
- One commit at a time: a close during File > Update waits for it, then replaces its picture
  (#74). A failed Close and Return brings the editor back with the equation (#75).
- Edit again on a text selection with more than our picture is refused with a beep (#78). The
  check reads the flat RTFD (U+FFFC for each picture); Pages' plain text writes a picture as
  a space and drops it at the ends of a selection.
- Only Cmd+E from Pages opens a Pages host. New Equation in the status menu and a reopen open a
  standalone editor (copy on close).
- When the editor is already open, Cmd+E brings it to the front.
- The app puts the user's clipboard back after each insert and edit again.
- When macOS ignores `NSApp.activate()` (after the Cmd+C round trip and after Update), the app
  activates itself through AXFrontmost.

## Fallback: native Pages equation (M7)
File > Insert as Pages Equation (LaTeX) closes the editor, sends Cmd+Option+E (Insert > Equation),
sets the LaTeX in the sheet's text area through AX, waits for Insert to be enabled and presses it.

| Test | Result |
|---|---|
| Cmd+E, x, Cmd+E, 2, then the fallback item | Works: `x^{2}` goes in as a native Pages equation (Edit menu: Undo Insert Equation). |
| First try | Failed: the LaTeX went into the inspector's font size field (#60). Fixed: only sheets and popovers are searched, and only their text area. |

### What Pages' equation dialog takes (#130)
Measured on macOS 27.3 Pages: the LaTeX is set in the dialog's text area through AX, then the
Insert button is checked 2 s later (0.8 s is too soon: the preview is not ready). Every
command the LaTeX writer emits was tried (about 390 strings, bisected). `PagesLaTeX` uses the
result.

| Pages rejects | Fallback writes instead |
|---|---|
| unicode-math names: `\hrectangle` `\parallelogram` `\adots` `\nwsearrow` `\neswarrow` `\carriagereturn` and the arrow-over-short-arrow forms | the character in `\text{}` (each one measured). The bare Unicode character is rejected. |
| ƛ (`\mathchar`) | `\text{ƛ}` |
| `\llbracket` `\rrbracket` | `[\![` `]\!]`, `\left[\!\left[ … \right]\!\right]` |
| `\stackrel` (≙) | `\overset{\wedge}{=}` |
| `\,` `\;` `\hspace{1pt}` (`\quad` is fine) | the MathType space character in `\text{}` |
| `\textdagger` | † in `\text{}` |
| `\begin{array}` (piles, aligned matrix columns) | pile: `aligned` with `&` before (left) or after (right) each line, `matrix` when centered. Matrix: `matrix`, so a column alignment is lost (`\hfill` is rejected) |
| `\xleftrightarrow` `\xrightleftharpoons` | `\overset{a}{\underset{b}{\longleftrightarrow}}`, same with `\rightleftharpoons` |
| `\boxed` (and `\fbox`) | lines: `\left|\underline{\overline{x}}\right|`, partial boxes with `\left.` / `\right.` (#158, each form measured) |
| `\hcancel` (horizontal strike, #158) | `\cancel` (in Pages it looks like the up slash) |
| `\substack` (long arrow over short, #158) | the plain pair `\rightleftarrows` / `\rightleftharpoons` |
| `\overbracket` `\underbracket`, `\xcancel` `\bcancel` | nothing: the fallback refuses before it touches Pages, and names them (close the editor to insert a picture) |

Taken as is: `\mathbb` `\mathfrak` `\Bbbk` `\oiint` `\ointclockwise` `\cancel` `\xrightarrow`
`\xleftarrow` `\overset` `\underset` `\mathop` `\begin{matrix}` `\begin{aligned}` `\begin{cases}`
and the other amssymb symbols.

Then one equation per palette through the real fallback (`MTR_LIVE_PAGES=1 swift test --filter
livePagesFallback`): 16 of 19 went in as native equations. Fences, Underbars and overbars, and
Boxes were refused up front with the message (they hold `\overbracket`, `\xcancel`, `\boxed`).

After #158 (boxes and labeled arrows rewritten, all 20 new forms measured): 17 of 19 palettes go in
through the fallback; Fences (`\overbracket`) and Underbars and overbars (`\xcancel`, `\bcancel`) are refused.
