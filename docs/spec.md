# Specification

## Goal
A native macOS app that gives the old MathType 6.x + Pages workflow on current macOS.
The app must match the MathType look, hotkeys and behavior as exactly as possible.

The old flow:
1. In Pages, the cursor is in a sentence. The user presses Cmd+E.
2. The editor window opens. The user builds the equation with the palettes and the keyboard.
3. The user closes the window ("Close and Return to Pages", Cmd+W).
4. The equation appears inline in the sentence, as a picture.
5. A double-click on the equation opened it again in the editor.

## History
| Date | Event |
|---|---|
| 2008-08 | Design Science released MathType 6 for Mac (Universal app). |
| 2011-06 | MathType 6.7 for Mac came out. 6.9 was Windows only. The last 6.x Mac build is 6.7h. |
| 2011-10 | Cmd+E was a custom shortcut. Design Science support told users to add an App Shortcut in System Preferences > Keyboard, with the menu title "MathType Equation". Source: https://web.archive.org/web/20261119131203/https://discussions.apple.com/thread/3404265 |
| Mechanism | Pages controlled MathType through Apple Events. Pages '09 kept the equation as PICT. Pages 5+ kept it as PDF. A double-click reopened MathType. Source: https://docs.wiris.com/en_US/mathtype-7-for-windows-and-mac/mathtype-with-pages-keynote-numbers |
| 2013-10 | Pages 5.0 kept the menu item "Insert > MathType Equation" but had many bugs. |
| 2017-03 | Pages 6.1 added native LaTeX/MathML equations (Insert > Equation, uses blahtex). |
| 2017-09 | WIRIS bought Design Science. |
| 2018-2019 | MathType 7 for Mac worked with Pages, but only up to macOS 10.14 Mojave. |
| 2019-10 | macOS 10.15 removed 32-bit apps. MathType for Mac was 32-bit, so it stopped. |
| Later | WIRIS: no Mac desktop version will replace MathType 7. |
| 2023-10 | WIRIS stopped all support for MathType 6.x. |

A port of the old binary is not possible. It is a 32-bit Carbon app, and the source code is not public.

## Decision: a new app
| Part | Behavior |
|---|---|
| App | Native macOS app (Swift/AppKit) for Apple Silicon. It stays in the menu bar and opens in less than 1 second. |
| Hotkey | Cmd+E opens the editor only when Pages is the front app. Other apps keep their own Cmd+E. |
| Editor | A structure editor. Each template has slots. Tab moves to the next slot. |
| Insert | On close, the app pastes the equation as a sharp PDF picture at the cursor in Pages. |
| Edit again | The app keeps the equation data inside the PDF. Select the equation in Pages and press Cmd+E to open it again. |
| Fallback | The app can also put LaTeX into the native Pages equation dialog (Insert > Equation, Cmd+Option+E). |

## Limits
| Item | Reason |
|---|---|
| Double-click to edit in Pages | Pages controls the double-click. Cmd+E on a selected equation replaces it. |
| Original icons and fonts | The original artwork and the "MT Extra" font belong to WIRIS. Draw new icons with the same layout and symbols. Do not copy files from the MathType DMG. |
| The "MathType" name | Use a different app name. |
| Baseline alignment | An inline picture can sit too high or too low in the line. See [phase1-results.md](archive/phase1-results.md). |

## UI specification (mostly MathType 7 Mac data, 6.7h not verified)
Mac rule: use Cmd where Windows uses Ctrl. In Cmd+T sequences, Control replaces the Windows Alt (example: slash fraction = Cmd+T, then Control+/). See [reference/mathtype6-mac-ui.md](reference/mathtype6-mac-ui.md).

| Function | Mac shortcut |
|---|---|
| Fraction / reduced fraction | Cmd+F / Cmd+T, Shift+F |
| Slash fraction | Cmd+/ |
| Square root / nth root | Cmd+R / Cmd+T, N |
| Superscript / subscript / both | Cmd+E / Cmd+L / Cmd+J |
| Parentheses / brackets / braces | Cmd+9 / Cmd+[ / Cmd+{ |
| Absolute value | Cmd+T, \| |
| Sum with both limits | Cmd+T, S |
| Integral with limits | Cmd+I |
| Matrix 2x2 / 3x3 / 4x4 / dialog | Control+M, then 2 / 3 / 4 / N (verified, Mac menu screenshot) |
| Styles: Math, Text, Function, Variable, Greek, Vector-Matrix | Cmd+Shift+= / E / F / V / G / B |
| Greek one character | Cmd+G, then the letter |
| Smaller / larger | Cmd+< / Cmd+> |
| Next / previous slot | Tab / Shift+Tab |
| Thin space / thick space | Control+Space / Control+Shift+Space |
| Nudge | Cmd+arrow keys |

Cmd+E opens the editor from Pages. Inside the editor, Cmd+E is superscript. This agrees with the old app, because the hotkey is active only in Pages.

Toolbar, from top to bottom:
- Row 1: 10 symbol palettes. Order: relational (≤≠≈), spaces and ellipses, embellishments, operators (±•⊗), arrows (→⇔↓), logical (∴∀∃), set theory (∉∩⊂), miscellaneous (∂∞ℓ), Greek lower case (λωθ), Greek upper case (ΛΩΘ).
- Row 2: template palettes. Order: fences, fractions and radicals, subscripts and superscripts, sums, integrals, underbars and overbars, labeled arrows, products and set theory, matrices, boxes (10 palettes).
- Row 3: the small bar.
- Row 4: the tabbed bar: Algebra, Derivs, Statistics, Matrices, Sets, Trig, Geometry, Tab 8, Tab 9.
- Under the bars: the ruler. The status bar shows Style, Size, Zoom and Color.

Fonts per style: Text, Function, Number = Times, plain. Variable = Times italic. Lower case Greek = Symbol italic. Upper case Greek and Symbol = Symbol, plain. Vector-Matrix = Times bold. Extra Math = a free font in place of MT Extra.

Sizes: Full 12 pt, Subscript 58%, Sub-subscript 42%, Symbol 150%, Sub-symbol 100%.

Menus: File, Edit, View, Format, Style, Size, Preferences (a separate menu, verified), Window, Help.
File > "Close and Return to Pages" (Cmd+W). File > Update (Cmd+S) puts the equation in the document.

Sources:
- https://pages.mtu.edu/~fmorriso/MathType-tipstricks-full.pdf
- https://docs.wiris.com/en_US/using-mathtype-7/mathtype-7-keyboard-shortcuts
- https://docs.wiris.com/en_US/menus
- https://help.apple.com/pages/mac/5.6/en.lproj/tanc121c3e2e.html

## Reference machine
The reference for "exact" is a Mac with MathType 6.7h that still runs with Pages.
Get from it: screenshots of each palette, tab, menu and dialog, plus the Help files and the 6.7h shortcut list.
Not done: access to one.

## Plan
| Phase | Result | Status |
|---|---|---|
| 1. Test | Paste a PDF equation inline in Pages. Check baseline, size, wrap and metadata. | Done. See [phase1-results.md](archive/phase1-results.md). |
| 2. Editor | Build the structure editor, palettes, shortcuts, styles and sizes. | Done. Released in 0.1.0 (pre-release). See [phase2-plan.md](archive/phase2-plan.md). |
| 3. Pages flow | Connect Cmd+E, the insert on close, and the edit again. | Done. Released in 0.1.0 (pre-release). See [phase3-results.md](archive/phase3-results.md). |
| 4. Compare | Compare each screen with MathType 6.7h on a Mac and correct the differences. | Not started. Waits for access to a Mac with MathType 6.7h. |

The current project status is in the [README](../README.md).

## Open questions
- The exact 6.7h Mac shortcuts (Control or Command for nudge, for Cmd+T second keys, and for matrices).
- The exact 6.x default tab contents and the Define Spacing values.
- Until a Mac with MathType 6.7h answers these, the code uses documented best guesses: see "Best-guess values (not verified on 6.7h)" in [reference/mathtype6-mac-ui.md](reference/mathtype6-mac-ui.md).
