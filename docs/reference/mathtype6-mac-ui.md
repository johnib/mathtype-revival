# MathType 6.x Mac UI reference

Purpose: the look and behavior that the new app copies. Written from public pictures and documents.
No pictures, PDFs or text copies are stored in this repo. Only our own description and the source links.

## How to read this file
| Confidence | Meaning |
|---|---|
| Verified | Seen in a Mac 6.x picture or document. |
| Inferred | Seen in Mac 5.x (the 6.x UI is the same where both can be seen), or in 7.x / Windows docs. The "From" column says which. |
| Best guess | No direct source; our choice from the nearest evidence. Marked "best guess, not verified on 6.7h". Listed in "Best-guess values" at the end. |
| Unknown | No source found. |

"Mac 5+6" means a Mac 5.x document, and a Mac 6.x picture that shows the same thing.

## Sources
| ID | Source | Version | URL |
|---|---|---|---|
| M5 | MathType User Manual, Macintosh (Jan 2004, 126 pp.) | Mac 5.x | https://web.archive.org/web/20040721025404/http://www.dessci.com/en/dl/MathType5MacManual.pdf |
| IZ | Indezine review "MathType 6 for Mac", Figure 3 (full window) | Mac 6.0 (2008) | https://www.indezine.com/products/powerpoint/addin/mathtype6formac.html (image: https://www.indezine.com/products/powerpoint/addin/images/mathtype6formac03.png) |
| DP | Design Science Mac product page, 2010 pictures: MathType with Pages and Keynote '09 (window, menu bar, status bar) | Mac 6.x | https://web.archive.org/web/20100102202326/http://dessci.com/en/products/mathtype_mac/misc/pages_from_word_popup.gif , https://web.archive.org/web/20100102202119/http://dessci.com/en/products/mathtype_mac/misc/keynote_popup.gif |
| DM | Design Science Mac product page pictures, first archived 2007-10 and still on the 6.x page in 2010-2015: Format > Matrix menu, Functions Recognized, Customize Keyboard, toolbar sizes | Mac 5.x (shown as 6.x) | https://web.archive.org/web/20100206020708/http://dessci.com/en/products/MathType_Mac/misc/matrix_del_row_popup.gif , https://web.archive.org/web/20100113064022/http://dessci.com/en/products/MathType_Mac/misc/func_recog_popup.gif , https://web.archive.org/web/20100206020914/http://dessci.com/en/products/MathType_Mac/misc/keybd_shortcuts_popup.gif , https://web.archive.org/web/20071030141905/http://www.dessci.com/en/products/mathtype_mac/misc/toolbar_sizes_full.gif |
| DS | Same page: Statistics tab (customized trainer toolbar) | Mac 5.x/6.x | https://web.archive.org/web/20140803081920/http://www.dessci.com/en/products/mathtype_mac/misc/drag_to_toolbar_popup.gif |
| DF | Design Science MathType Mac features page (2012) | Mac 6.7 | https://web.archive.org/web/2012/http://www.dessci.com/en/products/mathtype_mac/features.htm |
| EQP | A Design Science equation preferences file from 2010, read for its numbers, its fonts and what each value is for | 6.x (Windows fonts) | https://github.com/cesaryuan/papper/blob/main/src/pandoc_manuscript/mathtype/Times%2BSymbol%2012.eqp , https://github.com/christian-cahig/CALOLS/blob/main/Miscellaneous/Default%20MathType%20Preferences.eqp |
| K7 | WIRIS: MathType 7 keyboard shortcuts (every palette item, in order) | 7.x Win+Mac | https://docs.wiris.com/en_US/using-mathtype-7/mathtype-7-keyboard-shortcuts |
| MN7 | WIRIS: MathType 7 menus | 7.x | https://docs.wiris.com/mathtype/en/user-interfaces/mathtype-7-interface/mathtype-reference/menus.html |
| DL7 | WIRIS: MathType 7 dialogs (Windows pictures) | 7.x | https://docs.wiris.com/mathtype/en/user-interfaces/mathtype-7-interface/mathtype-reference/dialogs.html |
| TB7 | WIRIS: MathType 7 toolbars | 7.x | https://docs.wiris.com/mathtype/en/user-interfaces/mathtype-7-interface/mathtype-reference/toolbars.html |
| BM | Bob Mathews (Design Science), "Tips to make your life easier" handout | 6.x Win (some Mac notes) | https://pages.mtu.edu/~fmorriso/MathType-tipstricks-full.pdf |

Key finding: the Mac 5.x manual window (M5 p.12, p.33) and the Mac 6.0 window (IZ) show the same toolbar, the same default
tabs and the same default bar contents, item for item. So M5 is a good stand-in for 6.x where 6.x pictures are missing.

## 1. Main window

ASCII layout (default, all bars shown, small toolbar size):
```
+--------------------------------------------+
|o o o   MathType - Equation from Pages   (=)|  title + toolbar pill
+--------------------------------------------+
| 10 symbol palette buttons                  |  row 1
| 10 template palette buttons                |  row 2
+--------------------------------------------+
| small bar (18 cells)                       |  row 3
+--------------------------------------------+
|[Algebra][Derivs][Statistics]...[Tab 9]     |  tabs
| large tabbed bar (big cells, max 8)        |  row 4
| small tabbed bar (small cells)             |  row 5
+--------------------------------------------+
|   [L][C][R][=][.]  tab-stop buttons        |
| 0 .  .  .  1 .  .  .  2 .   ruler (inches) |
+--------------------------------------------+
|                                            |
|  equation area (white)                     |
|                                            |
+--------------------------------------------+
|Style: Math |Size: Full = 12|Zoom: 200%|Color:#|  status bar
+--------------------------------------------+
```

| Item | Fact | From | Confidence | Source |
|---|---|---|---|---|
| Toolbar parts | 5 parts: Symbol Palettes, Template Palettes, Small Bar, Large Tabbed Bar, Small Tabbed Bar. Tabs sit between Small Bar and Large Tabbed Bar. | Mac 5+6 | Verified | M5 p.12-13, IZ |
| Row 1 | 10 symbol palette buttons. Each button shows 3 sample glyphs: `≤≠≈`, `∆ab∴` (spaces/ellipses), `▫́ ▫⃗ ▫̈` (embellishments), `±•⊗`, `→⇔↓`, `∴∀∃`, `∉∩⊂`, `∂∞ℓ`, `λωθ`, `ΛΩΘ`. | Mac 6.0 | Verified | IZ, DP |
| Row 2 | 10 template palette buttons (not 9): fences `(▫) [▫]`, fraction+radical `▫/▫ √▫`, sub/superscript, sums `Σ▫ Σ̲▫`, integrals `∫▫ ∮▫`, under/overbars, labeled arrows, products+set theory `∏̲ ∪̲`, matrices `▫▫▫ ▦`, boxes `⌊▫ ▫⌋`-style boxes. | Mac 6.0 | Verified | IZ, DM toolbar sizes |
| Palette button look | Buttons in a grid with thin gray borders, light gray (Aqua) fill. The pressed button turns dark gray. The popup grid opens below it, like a menu. | Mac 6.0 | Verified | IZ |
| Bar cells | Each bar is a row of bordered cells, light gray fill. The large tabbed bar holds at most 8 items per tab. | Mac 5+6 | Verified | M5 p.33, IZ |
| Tabs | Aqua tabs. Active tab is blue (Aqua). Default names: Algebra, Derivs, Statistics, Matrices, Sets, Trig, Geometry, Tab 8, Tab 9. Double-click a tab opens Tab Properties (name + shortcut). | Mac 5+6 | Verified | M5 p.12, p.35, IZ |
| Ruler | Under the bars. 5 tab-stop buttons on a strip above the scale: left, center, right, relational (`=`), decimal (`.`). The first one (left) is selected (dark). Scale in inches, numbers 0, 1, 2 at each inch. Small inverted-T marks = default tab stops. Double-click the ruler opens Ruler Units. | Mac 5+6 | Verified | M5 p.12, p.111, IZ |
| Background | Toolbar and ruler area: light gray Aqua pinstripe. Equation area: white. | Mac 5+6 | Verified | M5 p.12, IZ, DP |
| Status bar | 4 areas: `Style: Math`, `Size: Full = 12`, `Zoom: 200%`, `Color:` + black swatch. Control-click an area = popup menu for that setting. Double-click Style/Size area = Define dialog. When the mouse is over the toolbar or a menu, the 4 areas are replaced by a message: item name + its shortcut (for example `Delete the current row ^M,D`). When the mouse moves over an equation, it can show size data like `H=0.639, W=4.458, B=12`. | Mac 5+6 | Verified | M5 p.12, DM matrix picture, DP |
| Window chrome | Standard Aqua document window: red/yellow/green buttons, centered title, the oval "toolbar" pill button at the top right (hides/shows the toolbar), grow box at bottom right. | Mac 5+6 | Verified | M5 p.12, DP |
| Window title | `Untitled 1` for a new window. From an app: `MathType - Equation from Pages`, `MathType - Equation from Keynote`, `MathType - Equation in Presentation1`. | Mac 6.x | Verified | IZ, DP |
| Default size | Not documented. The pictures show windows about 520 x 370 pt (IZ) at small toolbar size. The window is resizable. | Mac 6.0 | Unknown (estimate) | IZ |
| Toolbar sizes | Small (default), Medium, Large (Workspace Preferences). From the actual-size picture: small palette buttons are about 50 x 22 px; medium about 68 px wide; large about 85 px wide (our rough measures). | Mac 5.x | Inferred | M5 p.13, DM toolbar sizes |
| Zoom | View > Zoom: 100% (Cmd+1), 200% (Cmd+2), 400% (Cmd+4), 800% (Cmd+8), Other (25%-800%). Default zoom not stated; pictures show 200%, 300%, 400%. | Mac 5.x + 7.x | Inferred | M5 p.25, K7, DL7 |
| Show/hide | View menu toggles each of the 5 bars, the whole toolbar and the ruler. | Mac 5.x + 7.x | Inferred | M5 p.13, MN7 |

## 2. Palette contents

Order is the reading order of the popup grid (left to right, then down). The order lists come from K7 (7.x). Where
a 6.x or 5.x picture shows the grid, the K7 order matches it exactly (operators, miscellaneous), so we trust the order.
Shortcuts in this section are written as in K7 for Mac: Cmd where Windows has Ctrl (see section 5 for the exceptions).

### Symbol palettes (row 1)
| # | Palette | Items in order | Grid | Confidence |
|---|---|---|---|---|
| 1 | Relational `≤≠≈` | ≤ ≥ ≪ ≫ ≺ ≻ ◁(normal subgroup) ▷ ∼ ≈ ≃ ≅ ≠ ≡ ≜(delta equal) ≙(estimates) ≐(approaches limit) ∝ (18) | Unknown | Items Inferred (K7) |
| 2 | Spaces and ellipses `∆ab∴` | alignment mark, zero space, 1-pt space, thin space, thick space, em space, … ⋯ ⋮ ⋰ ⋱ (11) | Unknown. The thin space is the last cell of the top row (M5) | Inferred (K7, M5) |
| 3 | Embellishments | remove all; ′ ″ ‴ ‵(back prime); not (/), strike-through, cross-out, slash up, slash down; dot, 2 dots, 3 dots, 4 dots; under 1-4 dots; over-bar, tilde, arc frown, arc smile, hat, under-bar, under tilde, under arc frown, under arc smile; → ← ↔ ⇀ ↼ over; → ← ↔ ⇀ ↼ under (37) | Unknown | Inferred (K7) |
| 4 | Operators `±•⊗` | row 1: ± ∓ × ∗ / row 2: ÷ ⊕ ⊗ ⊙ / row 3: ⋅ ∙(medium dot) • ∘ / row 4: ⟨ ⟩ ⟦ ⟧ | 4 x 4 | Verified (IZ) |
| 5 | Arrows `→⇔↓` | ↔ → ← ↕ ↑ ↓ ⇔ ⇒ ⇐ ⇕ ⇑ ⇓ ⤢ ↗ ↙ ⤡ ↘ ↖ ⇄ (2 arrow-over-small-arrow forms) ⇌ (2 harpoon forms) ↦ ↵ (26) | Unknown | Inferred (K7) |
| 6 | Logical `∴∀∃` | ∴ ∵ ∍(small contains) ∃ ∀ ¬ ∧ ∨ (8) | Unknown | Inferred (K7) |
| 7 | Set theory `∉∩⊂` | ∈ ∉ ∪ ∩ ∪(Extra Math) ∩(Extra Math) ⊂ ⊃ ⊆ ⊇ ⊄ ∅ (12) | Unknown | Inferred (K7) |
| 8 | Miscellaneous `∂∞ℓ` | row 1: ∂ ℘ ℑ ℜ ℵ / row 2: ℝ ℤ ℂ ℚ ℕ / row 3: ∞ ℏ ƛ ℓ † / row 4: ∆ ∇ Ω ℧ ◊ / row 5: ∑ ∏ ∐ ∫ ° / row 6: ∠ ∡ ∢ ⊥ ∥ / row 7: △ □ ▭ ▱ ○ | 5 x 7 | Verified for Mac 5.x (M5 p.12, p.15); same in K7 |
| 9 | Greek lower case `λωθ` | α β χ δ ε φ ϕ γ η ι κ λ μ ν ο π ϖ θ ϑ ρ σ ς τ υ ω ξ ψ ζ (28; this is K7 keyboard order, the grid order may differ) | Unknown | Inferred (K7) |
| 10 | Greek upper case `ΛΩΘ` | Α Β Χ Δ Ε Φ Γ Η Ι Κ Λ Μ Ν Ο Π Θ Ρ Σ Τ ϒ Ω Ξ Ψ Ζ (24; K7 order) | Unknown | Inferred (K7) |

### Template palettes (row 2)
| # | Palette | Items in order | Count | Confidence |
|---|---|---|---|---|
| 1 | Fences | (▫) [▫] {▫} ⟨▫⟩ \|▫\| ‖▫‖ ⌊▫⌋ ⌈▫⌉ 4 interval forms ([▫) etc.), ket, bra, more interval forms, ⟦▫⟧; then one-sided: ( ) [ ] { } ⟨ ⟩ \| \| ‖ ‖ ⟦ ⟧ left and right; bra-ket; over/under horizontal brace; over/under horizontal bracket | 35 | Inferred (K7) |
| 2 | Fractions and radicals | full fraction, reduced fraction, full diagonal fraction, reduced diagonal fraction, slash fraction, √, n-th root, long division, long division with quotient | 9 | Inferred (K7) |
| 3 | Subscripts and superscripts | sup, sub, sub+sup, left sup, left sub, left sub+sup, over-script, under-script, over+under; big operator with sup / sub / sup+sub limits; big operator with over / under / over+under limits | 15 | Inferred (K7) |
| 4 | Sums | Σ no limits, Σ under, Σ under+over, Σ sub, Σ sub+sup | 5 | Inferred (K7) |
| 5 | Integrals | ∫ (none, over+under, sup+sub, under, sub); ∬ (none, under, sub); ∭ (none, under, sub); ∮ (none, under, sub); area ∯ and volume ∰ (none, under, sub); counter-clockwise and clockwise loop integrals (none, under, sub) | 26 | Inferred (K7) |
| 6 | Underbars and overbars | tilde, hat, arc, joint status, over-bar, double over-bar, under-bar, double under-bar, over → ← ⇀ ↔, under → ← ⇀ ↔, mid strike, X strike, / strike, \ strike | 20 | Inferred (K7) |
| 7 | Labeled arrows | for each of 9 arrow kinds (→, ←, ↔, ⇄ double, large-over-small, small-over-large, harpoons, large-over-small harpoon, small-over-large harpoon): upper text, lower text, both | 27 | Inferred (K7) |
| 8 | Products and set theory | ∏, ∐, ⋂, ⋃; each with: no limits, under, under+over, sub, sub+sup | 20 | Inferred (K7) |
| 9 | Matrices | 1x2, 2x1, 2x2, 1x3, 3x1, 3x3, 1x4, 4x1, 4x4, variable row, variable column, variable matrix (dialog) | 12 | Inferred (K7) |
| 10 | Boxes | box top+left, top+right, bottom+left, bottom+right, full box | 5 | Inferred (K7); the 10th button is Verified (IZ) |

Grid shapes of template popups: Unknown (no picture of an open template palette found).

## 3. Default bars and tabs

### Small bar (default, 18 cells)
`π θ ∞ ∈ → ∂ ≤ ≠ ± (▫) [▫] {▫} ▫/▫ Σ̲▫(under+over) √▫ ▫^▫ ▫_▫ ▫_▫^▫` - Verified for Mac 6.0 (IZ shows the same cells, partly hidden by a palette) and Mac 5.x (M5 p.33).

### Tabs (large bar / small bar)
| Tab | Large tabbed bar | Small tabbed bar | Confidence |
|---|---|---|---|
| 1 Algebra | √(a²+b²), lim x→∞, √(b²−4ac), (−b±√(b²−4ac))/2a, n!/(r!(n−r)!), 1/2 | ℤ, 𝕜, 𝔽, 𝕊, 𝔄, 𝔐, ⊸, ⊗, ⊕, ◁, ▷, [0,1], ∞, √2 | Verified (IZ, M5 p.33) |
| 2 Derivs | dy/dx, Δy/Δx, δy/δx, ∂²Ω/∂u² (more cells may be off-picture) | dx, dy, ∂x, ∂y, ℝ, ẍ, x⃛ (3 dots) | Inferred (Mac 5.x, DM functions picture) |
| 3 Statistics | Σᵢ₌₁ⁿ xᵢ, Σ xᵢ², Σ xᵢyᵢ, Σ (xᵢ−x̄)², X₁,…,Xₙ, (x−μ)/σ | μ_X, σ_X, σ²_X, X̄, Ȳ, x̄ | Inferred (DS, a trainer's toolbar; M5 says the Statistics tab has room for one more item, which fits 7) |
| 4 Matrices | 2x2 (a₁₁ a₁₂ / a₂₁ a₂₂) in parens, 3x3 aᵢⱼ in parens, m x n with ⋯ ⋮ ⋱ in parens, identity 2x2 (1 0 / 0 1), 5th cell cut off | … ⋯ ⋮ ⋰ ⋱ | Inferred (Mac 5.x, DM matrix picture) |
| 5 Sets | {x \| x ∈ A}, A ∪ B, A ∩ B, Aᶜ, ⋃ᵢ₌₁ⁿ Aᵢ, ⋂ᵢ₌₁ⁿ Aᵢ | ∅ ∈ ∉ ⊂ ⊃ ⊆ ⊇ ∪ ∩ ℕ ℤ ℚ ℝ ℂ | Best guess (best guess, not verified on 6.7h) |
| 6 Trig | sin²θ+cos²θ=1, tan θ = sin θ/cos θ, sin(α+β), sin⁻¹x, c² = a²+b²−2ab cos C, sin 2θ = 2 sin θ cos θ | sin cos tan cot sec csc, θ φ α β ° | Best guess (best guess, not verified on 6.7h) |
| 7 Geometry | AB̄ (segment), AB⃗ (ray), AB⃡ (line), arc AB, △ABC, ∠ABC | ∠ ∡ △ ⊥ ∥ ≅ ∼ ° ○ □ ▱ | Best guess (best guess, not verified on 6.7h) |
| 8 Tab 8 | empty | empty | Inferred (name Verified IZ) |
| 9 Tab 9 | empty | empty | Inferred (name Verified IZ) |

Keyboard: Cmd+F10 then 1..9 brings tab n to the front (Mac 5.x M5 p.35 and K7).

Sets, Trig, Geometry (best guess, not verified on 6.7h): no public source shows these tabs. Searched: M5 and the Mac 6.0/6.x pictures
(IZ, DP, DM, DS: Algebra, Derivs, Statistics, Matrices only), the Windows 6.x product page pictures (custom
trainer tabs such as Calculus, Stats, Fractions; the Trig/Geometry tab names are visible but closed), K7/TB7
(tab names only), the MathFlow toolbar docs (same 7 tab names, no contents), BM and the university handouts.
Our choice follows the Verified Algebra tab pattern: 6 expressions in the large bar, the subject's symbols in
the small bar, each symbol in the style its symbol palette gives it. Every cell inserts its expression.

## 4. Menus (Mac)

Menu bar: `MathType File Edit View Format Style Size Preferences Window Help` - Verified (DP 2010 Pages/Keynote pictures; DM).
Preferences is a top-level menu in 6.x Mac (in 7.x it moved into the MathType menu as a submenu).

Shortcuts below: K7/MN7 Mac column unless noted. `^` = Control.

| Menu | Items (in order) | Confidence |
|---|---|---|
| MathType | About MathType; Services; Hide MathType ⌘H; Hide Others ⌥⌘H; Show All; Quit MathType ⌘Q | Inferred (7.x minus Preferences) |
| File | New ⌘N; Open… ⌘O; Close ⌘W (from an app: "Close and Return to <doc>"); Save ⌘S (from an app: "Update <doc>" ⌘S); Save As…; Save a Copy As… (EGO only); Page Setup…; Print… ⌘P; up to 4 recent files | Inferred (7.x); "Close and Return" in spec |
| Edit | Undo ⌘Z; Redo ⌘Y; Cut ⌘X; Copy ⌘C; Paste ⌘V; Clear; Insert Symbol…; Select All ⌘A | Inferred (7.x; Mac 5.x has unlimited Undo/Redo, M5 p.21) |
| View | Zoom ▸ (100% ⌘1, 200% ⌘2, 400% ⌘4, 800% ⌘8, Other…); Show All ⇧⌘Y; Show Nesting ⇧⌘N; Symbol Palettes ⌥⌘K; Template Palettes ⌥⌘T; Small Bar ⌥⌘F; Large Tabbed Bar ⌥⌘L; Small Tabbed Bar ⌥⌘S; Toolbar ⌥⌘B; Ruler ⌥⌘R | Inferred (7.x; zoom keys also Mac 5.x M5) |
| Format | Align Left ⇧⌘L; Align Center ⇧⌘J; Align Right ⇧⌘R; Align At =; Align At .; — ; Align At Top; Align At Center (default, diamond mark); Align At Bottom; — ; Color ▸; Line Spacing…; Matrix ▸; Fence Alignment…; Inline Equation (check); Reset Nudge; — ; Define Spacing… | Verified (DM picture; same as 7.x) |
| Format > Matrix | Add Row Above ^M,A; Add Row Below ^M,B; Add Column To Left ^M,L; Add Column To Right ^M,R; — ; Delete Row ^M,D; Delete Column ^M,^D; — ; Change Matrix… ^M,C | Verified (DM picture). Note: 7.x docs say Delete Column = ^M, Shift+D |
| Format > Color | basic colors (Black, Red, Green, Blue, Cyan, Magenta, …); Other…; Edit Color Menu… | Inferred (7.x) |
| Style | Math (⌘ + ⇧ + =); Text ⇧⌘E; Function ⇧⌘F; Variable ⇧⌘V; Greek ⇧⌘G; Vector-Matrix ⇧⌘B; User 1 ⇧⌘U; User 2 ⌥⇧⌘U; Other…; Define… | Inferred (7.x; one-shots ⌘G ⌘B ⌘U ⌥⌘U also in Mac 5.x, M5 p.98) |
| Size | Full; Subscript; Sub-subscript; Symbol; Sub-symbol; User 1; User 2; Other…; Smaller ⌘<; Larger ⌘>; Reset Smaller/Larger; Define… | Inferred (7.x; Smaller/Larger keys also M5 p.107). No default keys for the sizes |
| Preferences | Cut and Copy Preferences…; Web and GIF Preferences…; Functions Recognized…; Workspace Preferences…; Customize Keyboard…; Object Editing Preferences…; Equation Preferences ▸ (Load from Default Settings…, Load from Preferences for New Equations, Load from File…, Save to Preferences for New Equations, Save to File…); up to 4 recent preference files | Menu Verified (DP); items Inferred (7.x, M5 p.102) |
| Window | Minimize ⌘M; Zoom; Bring All to Front; open windows | Inferred (7.x) |
| Help | MathType Help ⌘?; MathType Tutorials; MathType on the Web ▸; Unlock/Register MathType | Inferred (7.x) |

Close with an empty equation (#85): M5 p.70 says only that closing the MathType window updates
the document with the window's equation; it does not cover an empty window. We apply that rule:
the document gets what the window holds, so an empty window deletes the equation (the picture
put in by File > Update, or the one opened for editing), with no alert. A new equation that was
never put in leaves nothing. Confidence: Inferred (M5 p.70); the exact 6.x behavior is a gap.

## 5. Keyboard shortcuts (Mac)

Rule: Mac uses Cmd where Windows uses Ctrl, with these exceptions.

| Question | Answer | From | Confidence |
|---|---|---|---|
| Nudge | Cmd+←/→/↑/↓. Step = 1 pixel at the current zoom (1 pt at 100%, 1/8 pt at 800%). | Mac 5.x (M5 p.104) and 7.x (K7) agree | Inferred (strong) |
| Spaces | Shift+Space zero space; Control+Option+Space 1-pt; Control+Space thin (1/6 em); Control+Shift+Space thick (1/3 em). Alt: Cmd+K then 0/1/2/3/4 (4 = em space). In older Mac versions these used Cmd (M5). | Mac 5.x (M5 p.36, p.103) | Inferred (strong) |
| Tab character | Control+Tab | Mac 5.x (M5) and 7.x | Inferred (strong) |
| Cmd+T second keys | Where Windows uses Alt as the second key, Mac uses Control: slash fraction Cmd+T, ^/; under-script Cmd+T, ^L; big operator under limit Cmd+T, ^O; sum under limit Cmd+T, ^S; product under Cmd+T, ^P; coproduct under Cmd+T, ^C; union under Cmd+T, ^U. Option+key is free for user shortcuts (M5 tutorial assigns Cmd+T, Option+[). | 7.x (K7) + Mac 5.x | Inferred |
| Matrices | Control+M, then 2 / 3 / 4 / N for 2x2 / 3x3 / 4x4 / dialog; Control+M, A/B/L/R/D/^D/C to edit. Control on both Win and Mac. | Mac menu picture (DM) + M5 p.39 (^M,2) + K7 | Verified (menu picture) |
| Superscript | Cmd+E (Windows Ctrl+H) | M5, BM, K7 | Inferred (strong) |
| Subscript / both | Cmd+L / Cmd+J | M5, K7 | Inferred (strong) |
| Fraction / reduced | Cmd+F / Cmd+T, Shift+F | M5, K7 | Inferred |
| Root / nth root | Cmd+R / Cmd+T, N | K7 | Inferred |
| Fences | ( ) Cmd+9; [ ] Cmd+[; { } Cmd+{; ⟨ ⟩ Cmd+,; \| \| Cmd+T, \| | M5 (Cmd+{), K7 | Inferred |
| Integrals | Cmd+I (sup+sub limits); Cmd+Shift+I then: ! (none), S, 2, 3, C… (see K7). Example: Cmd+Shift+I, 2 = double integral (M5 p.19). | M5, K7 | Inferred |
| Sum / product | Cmd+T, S (under+over); Cmd+T, Shift+S (none) / Cmd+T, P | K7 | Inferred |
| Over-bar etc. | Cmd+^ (Cmd+Shift+6) then: - over-bar, ~ tilde, 6 hat, Right arrow… | K7 | Inferred |
| Embellish char | Cmd+Option+' prime; Cmd+" double prime; Cmd+Option+. dot; Cmd+_ bar; Cmd+6 then a key for the rest | K7 | Inferred |
| Symbols | Cmd+K then key (for example Cmd+K, I = ∞; Cmd+K, , = ≤); Cmd+Shift+K then key (± ×…); Cmd+D, Shift+R = ℝ | K7 | Inferred |
| Greek | Cmd+G then letter (m = μ, P = Π, q = θ, Shift+J = ϑ). Phi: f = ϕ U+03D5 (stroked shape), j = φ U+03C6 (loopy shape). See "Phi (#22)" below. | M5, K7 | Inferred (strong); phi code points best guess, not verified on 6.7h |
| Styles | Cmd+Shift+= Math; Cmd+Shift+E Text; Cmd+Shift+F Function; Cmd+Shift+V Variable; Cmd+Shift+G Greek; Cmd+Shift+B Vector | K7, BM | Inferred |
| One-shots | Cmd+G Greek; Cmd+B Vector-Matrix; Cmd+U User 1; Cmd+Option+U User 2; Esc cancels | M5 p.98 | Inferred (strong) |
| Replace template | Control+Q (one-shot: next template replaces the selected one) | DM Customize Keyboard picture shows "^Q … Replace Selected Template One-Shot" | Inferred (Mac 5.x picture) |
| Navigation | Tab / Shift+Tab next/previous slot; arrows (Left/Right: into a template's first slot, out after its last; slots in screen order, so a root's index comes before its radicand and a big operator's limits before its operand, #101); Cmd+Shift+←/→ skip over templates; Home/End slot start/end; Shift+arrows select; Cmd+Shift+S select slot; double-click selects slot; Option+click selects an embellishment or template part | M5 p.16-18, K7 | Inferred (strong) |
| Toolbar focus | Cmd+F5 symbol palettes, Cmd+F6 template palettes, Cmd+F7 small bar, Cmd+F8 large tabbed bar, Cmd+F9 small tabbed bar; Cmd+F10, n tab n; arrows move; Return inserts; Esc returns | M5 p.35, TB7 | Inferred (strong); the details are best guess 36 |
| Tab rule | Tab puts the insertion point after the last item of the next slot in the same template. From the last slot, it goes out of the template, to the place directly after it in the slot around it. Shift+Tab mirrors it (end of the previous slot; from the first slot, just before the template). In the top slot (no template to leave) Tab goes to the end of the first slot of the next template; after the last one it wraps to the end of the first slot of the equation, because Tab visits each slot in turn (M5 p.16). Shift+Tab mirrors it, wrapping to the end of the last slot (#83). | M5 p.16, p.23-27 (Tutorials 1-2: Tab takes the insertion point out of a superscript slot, and out of a denominator slot; summand, then lower limit, then upper limit, then out), p.37 (`Cmd+L n TAB ( a )`) | Verified (text) |
| Fence alignment | Cmd+Shift+A rotates fence alignment | K7 | Inferred |
| Spaces (more) | Shift+Space zero space; Control+Option+Space 1-pt space; Cmd+K, 0/1/2/3/4 (zero, 1-pt, thin, thick, em; Cmd+K, 4 is the only key for the em space). Widths: 0, 1 pt at any size, 1/6, 1/3 and 1 em of the slot size. Exported as LaTeX `\hspace{1pt}` `\,` `\;` `\quad` and MathML `mspace`. | M5 p.103 | Inferred (strong) |
| Cmd+T, rest | Cmd+T, ? reduced diagonal fraction; Shift+L over-script, L over+under-script; Shift+P / Shift+C / Shift+I / Shift+U = ∏ ∐ ⋂ ⋃ no limits; C / I / U = with both limits; Control+I = ⋂ lower limit; labeled arrows Shift+→ upper, Control+→ lower, → both (same with ← and ↑ for ↔). | K7 | Control for Windows Alt: best guess, not verified on 6.7h where K7 has no Mac column (Alt+I, arrows) |
| Integrals | Cmd+Shift+I, then ! (∫ none), S (both limits), Control+S (lower), Control+1 (subscript); @ / 2 / Control+2 for ∬; # / 3 / Control+3 for ∭; Shift+C / C / Control+C for ∮; Shift+A / A / Control+A for ∯; Shift+V / V / Control+V for ∰; Shift+← / ← / Control+← and Shift+→ / → / Control+→ for the loop integrals (none / under / subscript). | K7 | Cmd for Ctrl Inferred; Control for Alt best guess, not verified on 6.7h |
| Over/underbars | Cmd+^ (Cmd+Shift+6), then ~ tilde, 6 hat, 9 arc, J joint status, - over-bar, D double over-bar, _ under-bar, Shift+D double under-bar, → ← ↑ over arrows, Control+→ over harpoon, Shift+→ Shift+← Shift+↑ under arrows, Control+Shift+→ under harpoon, Control+- mid strike, X cross, / and \\ diagonal strikes. | K7 | Cmd for Ctrl Inferred; Control for Alt best guess, not verified on 6.7h |
| Return / Delete | Return = new line (pile). Delete at line start joins lines. Space does nothing unless style is Text. Hyphen becomes minus in Math. The ' key types a prime outside the Text and User styles (#602): the docs do not say it, best guess. | M5 p.14-18 | Inferred (strong) |

Control vs Command rule we use (best guess, not verified on 6.7h where marked):
| Windows key | Mac key | Evidence |
|---|---|---|
| Ctrl (first key) | Cmd | K7 general note; M5 |
| Ctrl+M matrix prefix | Control+M | Verified (DM menu picture) |
| Ctrl+Space / Ctrl+Shift+Space | Control+Space / Control+Shift+Space | M5 p.103 |
| Alt as the second key of Cmd+T | Control | K7 Mac column for 7 rows |
| Alt as the second key of Cmd+Shift+I and Cmd+^ | Control | best guess, not verified on 6.7h: K7 gives no Mac column; we follow the Cmd+T rows. K7's general note says "Alt = Option", so the 6.7h key may be Option |
| Ctrl+Alt (first key, View menu, User 2) | Cmd+Option | K7 Mac column |

macOS conflicts: Control+Space (input source), Control+←/→ (Mission Control "Move a space"), Control+1/2/3 (Desktop n, off by default) are taken by the system when on.

Phi (#22), best guess, not verified on 6.7h: the Mac 5.x manual (M5 p.42, Tutorial 4) uses Cmd+G, F, and its screen picture shows the
stroked phi (circle with a vertical stroke), in Symbol and in Euclid Symbol. In the Symbol font the letter f is
glyph "phi" and j is "phi1" (loopy). Unicode 3.0 swapped the reference glyphs of U+03C6 and U+03D5: today
U+03D5 is drawn stroked and U+03C6 loopy (STIX Two Math, the app's math font, follows this). K7 names
F = "Greek phi symbol" (U+03D5) and J = "Greek small letter phi" (U+03C6), which keeps the shapes. So the code
maps F to U+03D5 ϕ and J to U+03C6 φ: Cmd+G, F shows the same stroked shape as 6.x. (Old text extractors map
Symbol f to U+03C6 by glyph name, which is why the M5 text layer says φ.)
The Symbol font itself still maps the code points the old way (U+03D5 gives the loopy "phi1", U+03C6 the
stroked "phi"), so the layout asks Symbol for the other phi: the drawn shape, the code point and the LaTeX
(`\phi` stroked, `\varphi` loopy) agree (#154).

Shortcut display format in Mac menus and status bar: `⇧⌘L` style in menus, `^M,D` for two-key sequences (comma between keys). Verified (DM picture).

## 6. Dialogs

### Define Spacing (Format menu)
30 dimensions (M5 p.100). The values are the numbers in EQP, and they agree with the 7.x dialog picture (DL7). Click a row to see a picture of that dimension. Buttons: OK, Cancel, Help, Apply, Factory settings (Reset in 5.x). Check box "Use for new equations" (on). Units: in, cm, pt, pi, %.

| # | Label (rows 1-7 as in DL7, rows 8-30 ours) | Default |
|---|---|---|
| 1 | Line spacing | 150% |
| 2 | Matrix row spacing | 150% |
| 3 | Matrix column spacing | 100% |
| 4 | Superscript height | 45% |
| 5 | Subscript depth | 25% |
| 6 | Sub/superscript gap | 8% |
| 7 | Limit height | 25% |
| 8 | Limit depth | 100% |
| 9 | Limit line spacing | 100% |
| 10 | Numerator height | 35% |
| 11 | Denominator depth | 100% |
| 12 | Fraction bar overhang | 8% |
| 13 | Fraction bar thickness | 5% |
| 14 | Subfraction bar thickness | 2.5% |
| 15 | Fraction gap | 8% |
| 16 | Fence overhang | 8% |
| 17 | Operator spacing | 100% (of normal) |
| 18 | Non-operator spacing | 100% (of normal) |
| 19 | Character width | 0% |
| 20 | Minimum gap | 8% |
| 21 | Radical gap, vertical | 17% |
| 22 | Radical gap, horizontal | 8% |
| 23 | Radical width | 100% |
| 24 | Embellishment gap | 12.5% |
| 25 | Prime height | 45% |
| 26 | Box stroke thickness | 5% |
| 27 | Strike-through thickness | 5% |
| 28 | Matrix line thickness | 5% |
| 29 | Radical stroke thickness | 5% |
| 30 | Horizontal fence gap | 10% |

Confidence: values Inferred (EQP, 6.x for Windows, 2010; a second file has the same 30 values; spacing is
font-independent, so Mac should match; Mac default = these values, best guess, not verified on 6.7h). Rows 1-7 labels Inferred (7.x picture DL7).
Labels 8-30 are our own words for what each value is for (best guess, not verified on 6.7h). % = percent of Full size unless marked "of normal".
The code (SpacingDimension.factoryValue, Spacing in FontTable.swift) uses exactly these 30 values.

How each row reaches the layout (EditorSettings.layoutSpacing, #88, #157):
- Set directly (the layout field is in % of the size): rows 1, 2, 3, 12, 16, 20, 22, 24, 26, 27, 28 (#164).
- Scale (layout value x row value / factory value), so the factory values keep the STIX Two Math MATH
  layout: 4, 5, 6, 7, 8, 10, 11, 13, 14 (fractions in Subscript and Sub-subscript slots), 15, 17 (binary,
  relation and big operator spaces), 18 (function and punctuation spaces, best guess), 21, 29, 30.
- 19 Character width: that % of the slot size after each character. 25 Prime height: primes move up by
  (value - 45)% of the slot size.
- No layout meaning here, marked "(not used)" in the dialog: 9 (a limit is one line), 23 (the radical is
  the STIX glyph at its own width).

Automatic spacing between items (not a Define Spacing row; "Operator spacing 100% of normal" scales it):
| Item | Code value | Evidence |
|---|---|---|
| Around + − ± (binary), full-size slots | 17% (about 1/6 em) | M5 p.103 gives 1/3 em around relations and arithmetic operators. Our measure of the M5 p.42 screen picture (12 pt, 100%) gives about 0.2-0.3 em including glyph side bearings: between thin and thick. Kept: best guess, not verified on 6.7h |
| Around = ≤ ∈ (relation), full-size slots | 22% | same; best guess, not verified on 6.7h. ∈ gets the same space as = (#87); it looks a little tighter only because its Symbol glyph has smaller side bearings (26 vs 42 units/1000, 0.2 pt at 12 pt) |
| None in Subscript / Sub-subscript slots | 0 | M5 p.103 (Inferred, strong) |
| Function name and argument (sin x) | 17% (thin space, 1/6 em). With scripts on the name the space goes after the scripts: sin²x (#151) | M5 p.97, p.103 (Inferred, strong); TeX `\sin^2 x` |
| Before a function name after an operand (2 sin x, θ cos θ) | 17% (thin space) | TeX Ord-Op thin space (#152). Best guess, not verified on 6.7h |
| After , and ; | 17% | best guess, not verified on 6.7h |
| Before a big operator (∫ ∮ ∑) after an operand: 1/(2πi)∮ | 17% (thin space) | TeX Ord-Op thin space; the issue screenshot shows MathType 6 leaves a gap (#120). Best guess, not verified on 6.7h |
| Italic letter before an opening fence: f( | its italics correction | TeX italic correction; MathType 6 output keeps the f hook clear of "(" (#119) |

### Define Styles (Style > Define)
Mac 5.x picture (M5 p.42-43): Simple / Advanced radio buttons. Buttons: OK, Cancel, Help, Apply, Reset; check box "Use for new equations" (on).
- Simple: Primary font popup (Times); Greek and math fonts popup ("Symbol and MT Extra"); [x] Italic variables; [x] Italic lower-case Greek.
- Advanced: one row per style: Style name, Font popup, Bold, Italic.

| Style | Mac default font | Bold | Italic | Confidence |
|---|---|---|---|---|
| Text | Times | - | - | Inferred (Mac 5.x picture) |
| Function | Times | - | - | same |
| Variable | Times | - | yes | same |
| L.C. Greek | Symbol | - | yes | same |
| U.C. Greek | Symbol | - | - | same |
| Symbol | Symbol | - | - | same |
| Vector-Matrix | Times | yes | - | same |
| Number | Times | - | - | same |
| Extra Math | MT Extra | - | - | same |
| User 1 | Courier | - | - | same |
| User 2 | Times | - | - | same |

(Windows 6.x EQP: same pattern with Times New Roman and Courier New.)

### Define Sizes (Size > Define)
| Size | Default | Confidence |
|---|---|---|
| Full | 12 pt | Inferred (EQP, DL7 picture) |
| Subscript/Superscript | 58% | same |
| Sub-Subscript/Superscript | 42% | same |
| Symbol | 150% | same |
| Sub-symbol | 100% | same |
| User 1 | 75% | same |
| User 2 | 150% | same |
| Smaller/Larger Increment | 1 pt | same |
Layout like Define Spacing: list left, picture right, OK/Cancel/Help/Apply/Factory settings, "Use for new equations". Mac 6.x picture: Unknown.

### Matrix (template palette "variable matrix", or Format > Matrix > Change Matrix…)
Rows (2), Columns (2); [ ] Equal column widths; Column alignment: Left / Center (default) / Right / At = / At .; [ ] Equal row heights; Row alignment: Top / Baseline (default) / Bottom; a preview grid where a click between cells cycles partition lines solid → dashed → dotted → none; button "Clear all lines"; OK, Cancel, Help. Inferred (7.x Windows picture, DL7).

### Other dialogs
| Dialog | Content | Confidence |
|---|---|---|
| Workspace Preferences | Toolbar size: Small (default) / Medium / Large. Insertion point thickness: Small/Medium/Large. Empty slot thickness: Small/Medium/Large. Ruler units: Inches. Colors: Selection = aqua, Background = white, Spaces = gray, Alignment marks and tabs = red, Empty slots = green. [ ] Show character and template codes in status bar. [ ] Allow TeX language entry from the keyboard. | Inferred (7.x DL7); toolbar sizes also M5 |
| Functions Recognized | List (arccos, arcsin, arctan, arg, cos, cosh, cot, coth, cov, csc, deg, …), New function field, Add, Remove, Reset, OK, Cancel, Help | Inferred (Mac 5.x picture DM) |
| Customize Keyboard | Command tree, Description box with a glyph preview, "Enter new shortcut key(s)" field, "Assigned to:" text, "Current keys" list, Close, Help, Reset all…, Reset selection…, Assign, Remove. No Cancel. | Inferred (Mac 5.x picture DM) |
| Line Spacing | value + unit (in, cm, pt, pi, %); default 150% | Inferred (7.x) |
| Fence Alignment | 3 alignment pictures/choices; defaults for "pointy" and other fences | Inferred (7.x) |
| Tab Properties | Tab name, keyboard shortcut | Inferred (M5, 7.x) |
| Insert Symbol | View by Font/Style/…, font popup, Bold/Italic, Range popup, glyph grid, Insert, Close, Help, Unicode and font position readout | Inferred (Mac 5.x picture DM) |

## 7. Rendering defaults

| Item | Fact | From | Confidence |
|---|---|---|---|
| Fonts | See Define Styles table: Times / Symbol / MT Extra; variables and lower-case Greek italic; Vector-Matrix bold. | Mac 5.x picture, EQP | Inferred |
| Sizes | Full 12 pt; sub 58%; sub-sub 42%; symbol 150%; sub-symbol 100%. Templates never go below Sub-subscript. | EQP, M5 p.99-100 | Inferred |
| Empty slot | Dotted rectangle outline, green (Workspace default color). In the M5 picture the empty slot is a small green dashed box. | M5 p.12, DL7 | Inferred (strong) |
| New window | One empty slot (small dotted box) with the blinking insertion point. | M5 p.14 | Inferred (strong) |
| Insertion point | Blinking L-shape: a vertical line plus a horizontal line along the bottom of the slot. The vertical line spans the slot height; the horizontal line runs along the slot bottom, so its size shows which slot you are in. Thickness Small by default. | M5 p.12, p.16 | Inferred (strong) |
| Selection | Light blue (aqua) background behind the selected items. | M5 p.12, DS picture, DL7 | Inferred (strong) |
| Show Nesting | Each slot gets a gray recessed background. | M5 p.16, MN7 | Inferred |
| Color | Default equation color black (status bar swatch black). | DP picture | Verified |
| Spacing | Thick spaces around relations and + − in full-size slots, not in reduced slots; thin space around recognized functions (sin, cos…). | M5 p.97, p.103 | Inferred (strong) |
| Character substitution | In Math style: hyphen → minus from Symbol; ( ) [ ] { } + = taken from Symbol style; digits use Number style. | M5 p.98 | Inferred (strong) |

## Corrections to docs/spec.md
- 10 template palettes, not 9: the 10th is Boxes.
- In 6.x Mac, Preferences is a top-level menu between Size and Window, not inside the app menu.
- Matrix shortcuts use Control on Mac (^M,2), confirmed by a Mac menu picture.
- Nudge uses Cmd+arrows on Mac. Spaces use Control+Space (thin) and Control+Shift+Space (thick), not Cmd.
- Cmd+T second keys: Control replaces Windows Alt (for example slash fraction Cmd+T, ^/).
- Smaller / Larger: Cmd+< / Cmd+> (same as spec).

## Gaps
- No picture of an open template palette, and no grid shape for 8 of the 10 symbol palettes (only Operators 4x4 and Miscellaneous 5x7).
- Default contents of the Sets, Trig and Geometry tabs (best guess in the code); the full Derivs and Matrices large bars (pictures are cut off).
- Exact Mac 6.x text of the Edit, File, Window and Help menus (we use 7.x).
- Mac 6.x pictures of Define Spacing, Define Sizes, Matrix, Workspace Preferences (we have Windows 7.x pictures and a Mac 5.x Define Styles).
- Labels of Define Spacing rows 8-30 (best guess).
- Default window size and default zoom.
- What 6.x does when an equation window from a document closes empty (we delete the equation, #85).
- Whether 6.7h changed any default shortcut versus 7.x (for example Delete Column ^M,^D in the Mac picture vs ^M,Shift+D in 7.x docs).
- A Mac with MathType 6.7h (issue #5) can close all of these in one session.

## Best-guess values (not verified on 6.7h)

Every item below is a best guess, not verified on 6.7h. The code uses these values until a Mac with MathType 6.7h (issue #5) confirms or corrects them.

| # | Item | Our value (in code) | Source of the guess |
|---|---|---|---|
| 1 | Sets tab | Section 3 row 5 (Bars.swift `sets`) | Algebra tab pattern; Set theory palette symbols (K7). No source shows the tab |
| 2 | Trig tab | Section 3 row 6 (Bars.swift `trig`) | Algebra tab pattern; standard identities; functions from Functions Recognized (DM) |
| 3 | Geometry tab | Section 3 row 7 (Bars.swift `geometry`) | Algebra tab pattern; Miscellaneous palette geometry symbols (M5, K7) |
| 4 | Cmd+G, F / Cmd+G, J | U+03D5 ϕ / U+03C6 φ (GreekLetters.map) | M5 p.42 picture (stroked shape for f), K7 names, Unicode 3.0 glyph swap |
| 5 | Control for Windows Alt after Cmd+Shift+I, Cmd+^, and Cmd+T rows without a Mac column | Control (KeyBindings.swift) | K7 Mac column of the other Cmd+T rows. Option is the other candidate |
| 6 | Over/underbar prefix | Cmd+^ (Cmd+Shift+6) | K7 Ctrl+^ with Cmd for Ctrl |
| 7 | Integral prefix | Cmd+Shift+I | K7 Ctrl+Shift+I with Cmd for Ctrl |
| 8 | Delete Column | Control+M, Control+D | DM Mac picture (Verified for 5.x/6.x picture); 7.x says Control+M, Shift+D |
| 9 | Define Spacing defaults on Mac | The 30 EQP values (section 6) | EQP (6.x for Windows, 2010) |
| 10 | Define Spacing labels 8-30 | Our own words | What each EQP value is for |
| 11 | Binary / relation / punctuation spacing | 17% / 22% / 17% of Full | M5 p.103 text vs M5 p.42 picture measure |
| 12 | Default window size, zoom | 516 pt wide (EditorWindowController.defaultWidth), 200% zoom | IZ picture (about 520 x 370 pt); most status bars in pictures show 200% |
| 13 | Symbol palette grids (8 of 10), template palette grids | Column counts in PaletteCatalog / TemplatePalettes | K7 order, our column counts |
| 14 | File / Edit / Window / Help menu items | 7.x items (section 4) | MN7 |
| 15 | Define Sizes, Matrix, Workspace Preferences dialogs | 7.x Windows pictures (section 6) | DL7 |
| 16 | Align At = / Align At . (#164) | Split before the first relation symbol not inside a template (=, <, ≤…), or before the first "."; a line without one ends at the alignment point (`Slot.alignmentSplit`). An alignment mark in the line goes before the relation symbol; only TeX entry puts one in (#542) | MathType 7 "relation align" / "decimal align" docs; the no-split rule is ours |
| 17 | Align At Top / Bottom (#164) | Top: the first line's baseline on the baseline; Bottom: the last line's (`M4Layout.grid`) | MathType 7 docs; LaTeX `array[t]` / `[b]` mean the same |
| 18 | Matrix partition lines (#164) | Only between cells (no outer border); dashed = dashes of 4 line widths with gaps of 2, dotted = squares with gaps of 2 (`M4Layout.lineRects`) | DL7 picture shows lines between cells; dash lengths are ours |
| 19 | Format > Color menu (#164) | Black, Red, Green, Blue, Cyan, Magenta, Yellow as pure RGB (#000000, #FF0000, #00FF00, …), then Other… (`ColorMenu.colors`). No Edit Color Menu… | MN7 lists the basic colors, no values |
| 20 | Define Styles Simple mode (#221) | Opens in Simple when the styles fit the Simple mapping, else Advanced; Greek and math font sets "Symbol and STIX Two Math" (factory) and "STIX Two Math" (`SimpleStyles.fontSets`) | The mapping itself is from the MathType 7 docs (DL7); the open mode and the set list are ours (MT Extra is not ours) |
| 21 | Define dialogs Help (#221) | The Mac round help button between Factory Settings and Apply; it shows a short text on what the dialog does in this app | 6.x Help opened MathType Help, which we do not copy |
| 22 | View > Show All / Show Nesting look (#220) | Show All: each MathType space gets a gray box as wide as the space, half the line's ascent high (a zero space: a gray line). Show Nesting: each slot but the top one gets a 10% gray fill with a darker top and left edge, so nested slots are darker. Both kept for the next equation (`Renderer.draw`) | MN7 says what they show (spaces, tabs, alignment marks; gray recessed slot backgrounds) but not the shapes |
| 23 | Line Spacing… (#219) | Sets the gap from the line above to this pile line (MN7: only that line; baseline to baseline); stored in % of Full, used like Define Spacing row 1 (`Slot.lineSpacing`) | Which gap (above or below) is not in the docs |
| 24 | Fence Alignment defaults (#219) | Both "pointy" (⟨ ⟩) and other new fences start at the first choice (the axis-centered fence this app had before); the three choices follow DL7's text (`FenceAlignment`) | DL7 says there are two defaults, not their values |
| 25 | Inline Equation (#219) | On for new equations; it changes the MathML `display` only (the picture is the same, as MN7 says for OLE objects) | The 6.x default is not documented; on keeps this app's MathML |
| 26 | Nudge (#219) | Cmd+arrows move the selected items one pixel at the zoom; no selection beeps; the nudge moves the item only, not what follows it, and is not in LaTeX / MathML | M5 p.104 gives the keys and the step |
| 27 | Cut and Copy Preferences (#222) | Choices: equation object (default, DL7), LaTeX or MathML text. "Include translator name" off by default, as a first comment line `% Translator: LaTeX (…)`; "Include equation data" on (DL7 recommends it) as a last comment line `MTRV1B64:` + base64 of the equation JSON, which Paste reads back | DL7 gives the options, not the 6.x text forms |
| 28 | Workspace Preferences (#222) | Small / Medium / Large = 1 / 2 / 3 screen points for the insertion point and the empty slot outline; colors: selection #B3D6FF, background white, empty slots #009900 | DL7 names the choices and colors (aqua, white, green), not the sizes |
| 29 | Equation preferences files (#222) | This app's JSON (`.mtrprefs`) of the styles, sizes and spacing; Load from File… sets this equation and new equations | MN7: Load / Save to File; the .eqp format is not copied |
| 30 | Ruler units (#234) | Inches / centimeters / points / picas; labels every inch, every cm, every 72 pt, every 6 pi; tab stops stay in inches (`RulerUnit`) | DL7 lists the units, not the label steps for pt and pi |
| 31 | Edit Color Menu (#234) | Up, Down, New… (a copy of the selected color, after it), Edit… (name and color), Remove, Set as default… (new equations type in it; a check mark in the list), Default Settings; no "Other colors in use" list | DL7 names the controls; the app keeps no list of colors in open windows |
| 32 | Customize Keyboard (#234) | A category popup over the command list stands for the command tree; changes are kept at once (Close, no Cancel, as DL7); it covers the editor's keys, not the menu keys; the toolbar tooltips show the standard keys | DL7 / DM picture show a tree and the buttons |
| 33 | Toolbar size (#249) | Medium and Large draw the Small toolbar 68/50 and 85/50 times bigger (`ToolbarSize`); the palette popups keep their size | M5 p.13 names the sizes; the factors are our rough measures of the DM toolbar-sizes picture |
| 34 | TeX entry (#249) | Off by default. A typed backslash starts it; the TeX shows in the status bar; Return (or Tab) reads it into the equation as one undo step, Escape drops it, Delete takes back a character. Paste reads plain text with TeX markup (\, ^, _, {) as TeX when it is on. Reader: letters, digits, operators, Greek, the writer's symbols, \frac, ^ _, \sqrt[n], \sum \prod \int with limits (one atom as the operand), \left \right; unknown commands stay as text (`TeXReader`) | DL7 names only the check box; MathType has "Toggle TeX" (Alt+\) and TeX paste, not the 6.x key flow |
| 35 | TeX entry and big operators (#305) | A sum, integral or product takes the next atom with its own scripts as its operand (`\sum x^2` is the sum of x²); TeX that ends with one leaves the insertion point at the end of its operand | TeX has no operand; MathType's template puts the insertion point in its slot |
| 36 | Toolbar focus details (#354) | Left/Right move in the part and wrap at its ends; Up/Down go to the part above or below that shows; Return on a palette button opens its grid with the keyboard on the first cell, where the arrows move by cell and row (stopping at the edges), Return inserts and Esc closes the grid; a hidden part (or an empty tab) takes no keyboard and beeps; a key the toolbar does not use goes back to the equation (a typed letter is typed there, Cmd+F5..F10 keep the keyboard in the toolbar); the focused item's name shows in the status bar (`PaletteToolbarView` keyboard focus). macOS takes Cmd+F5 for VoiceOver while that system shortcut is on | M5 p.35 and TB7 give the keys and "arrows move, Return inserts, Esc returns" only |
| 37 | Selection (#500) | A drag selects in the innermost slot that has both ends, with whole templates. In a drag, the pointer above or below the slot where it began stays in that slot. Shift+click extends. Copy as LaTeX and MathML take the selection, as Copy does. Shift+Cmd+arrows are Skip Left / Right (M5 p.17), so they do not select to the end of the line as in other Mac apps. Option+arrows and Option+Delete work on a run of letters, a number, or one other item. Not done: Option+click on a part of a template, drag and drop of a selection (M5 p.18, p.30) | M5 p.18 gives the drag, the double-click, Shift+arrows and that Cut, Copy and Nudge use the selection; not what a drag over a template edge does, nor the Option keys |

### Screenshots to take on a Mac with MathType 6.7h
- [ ] Each tab of the tabbed bar (click Sets, Trig, Geometry; also Derivs and Matrices with the window wide enough to show all cells). Items 1-3.
- [ ] A new equation with Cmd+G, F then Cmd+G, J, at 400% zoom. Item 4.
- [ ] Preferences > Customize Keyboard: the Integral templates, Underbar and overbar templates, Labeled arrow and Products groups, with the shortcut list visible. Items 5-7.
- [ ] Format > Matrix submenu (Delete Column shortcut). Item 8.
- [ ] Format > Define Spacing: scroll the list to show all 30 rows. Items 9-10.
- [ ] An equation `a+b=c` and `sin x` at 800% zoom, to measure the automatic spaces. Item 11.
- [ ] File > New: the window at its first size, the status bar zoom. Item 12.
- [ ] Every symbol and template palette opened. Item 13.
- [ ] File, Edit, Window, Help menus opened. Item 14.
- [ ] Size > Define, Format > Matrix > Change Matrix, Preferences > Workspace Preferences. Item 15.
