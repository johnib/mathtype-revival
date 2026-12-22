# Payload format

Each equation picture that the app puts into Pages is a one-page PDF. The PDF also holds the
equation itself as data, so that the app (or another tool) can open the equation again. This
document describes that data.

Code: `Sources/MathExport/Payload.swift`, `Sources/MathExport/PDFExport.swift` and
`Sources/MathCore/Codec.swift`.

## The payload string

```
MTRV1:<JSON>
```

- `MTRV1:` is a fixed prefix. A string without it is not a payload.
- `<JSON>` is the equation as UTF-8 JSON (see below).
- The JSON is at most 1 MiB (`EquationCodec.Limits.maxPayloadBytes`). A reader refuses a larger
  payload, an equation nested more than 32 levels, more than 50,000 items and slots, or a matrix
  side over 64.

## Where the PDF keeps it

The payload is written to three places. A reader takes the first one that holds a valid payload,
in this order:

| Order | Place | Key |
|---|---|---|
| 1 | PDF Info dictionary | `Keywords` |
| 2 | PDF Info dictionary | `Subject` |
| 3 | XMP metadata packet | `mtr:payload` |

The Info dictionary also has `Creator` = the app name.

The XMP packet uses the namespace `urn:mathtype-revival:1` with the prefix `mtr`:

```xml
<rdf:Description rdf:about="" xmlns:mtr="urn:mathtype-revival:1">
  <mtr:payload>MTRV1:{...}</mtr:payload>
  <mtr:descent>11.0</mtr:descent>
</rdf:Description>
```

- `mtr:payload` is the payload string, XML-escaped (`&amp;`, `&lt;`, `&gt;`).
- `mtr:descent` is the depth of the picture below the text baseline, in points. The app rounds
  it up to whole points, because Pages takes the Baseline Shift in whole points only.

The page itself: the media box is the width by the height of the equation, rounded up to whole
points, and the baseline is at y = descent.

## The JSON

The JSON is the `Equation` type of MathCore, written with Swift `Codable`. An example for
x² + 1/2:

```json
{
  "formatVersion": 6,
  "root": {
    "size": "full",
    "items": [
      { "char": { "ch": "x" } },
      { "template": { "kind": "superscript",
                      "slots": [ { "size": "sub", "items": [ { "char": { "ch": "2" } } ] } ] } },
      { "char": { "ch": "+" } },
      { "template": { "kind": "fraction",
                      "slots": [ { "size": "full", "items": [ { "char": { "ch": "1" } } ] },
                                 { "size": "full", "items": [ { "char": { "ch": "2" } } ] } ] } }
    ]
  }
}
```

- `root` is a slot. A slot has a `size` and a list of `items`.
- An item is a `char` (`ch`, the character, and optional keys such as `style`, `size`, `font`,
  `emb` for embellishments, `color` as `"#RRGGBB"` and `nudge`) or a
  `template` (a `kind` and its `slots`).
- The character U+2060 is an alignment mark: a line with Align At = splits there. It has no width and is not drawn.
  Version 0.2.1 and older split the line at its relation symbol.
- `styles` (optional, version 6) is the equation's own style definitions (Style > Define). Each key is a
  style name (`text`, `function`, `variable`, `lcGreek`, ...), each value
  `{ "family": ..., "bold": ..., "italic": ... }`. A reader drops style data with more than 32
  entries or a family name over 256 characters, and keeps the equation.
- `sizes` (optional, version 6) is the equation's own Size > Define: `{ "full": points,
  "percent": { "sub": 58, ... }, "increment": points }`. `spacing` (optional, version 6) is its
  own Format > Define Spacing, by dimension name (`lineSpacing`, ...), in percent. A reader drops a
  table with values out of range (Full 1–1000 pt, percents 1–1000, spacing 0–10000) and keeps the equation.
- The editor writes these three tables for each equation, with all their entries (about 1.5 KB; the example
  above leaves them out). So an equation keeps its look when the preferences for new equations change (#498).
- `functions` (optional, version 6) is the function names that the Math style recognized in this equation, such as
  `["sin", "log"]`; `[]` when there are none. These letters are upright; other Math-style letters are italic. So a
  change in Preferences > Functions Recognized does not change an old equation (#526). A reader drops a list
  with over 256 names or a name that is not 1 to 15 Latin letters. Without it, a reader uses its own list.
- For a table that is not there, the editor uses the preferences for new equations. 0.2.0 and 0.2.1 wrote a
  table only when it was not the same as those preferences. Older versions wrote none.
- A reader takes a number of a character or a line that is over its limit as the limit: `pointSize`
  1000, `sizeSteps` ±10000, `lineSpacing` 0–10000. No size is drawn larger than 10000 pt.
- Keys that a reader does not know are ignored, so later additions stay readable by older
  readers as far as possible.

### Versions

`formatVersion` is the version of the JSON. The app writes the current version
(`Equation.currentFormatVersion`, today 6) for new equations, and reads every version from 1
to the current one. A reader refuses a higher version than it knows.

| Version | Added |
|---|---|
| 1 | Characters only. |
| 2 | Templates. |
| 3 | Big operators, matrices, piles, bars, accents, labeled arrows, boxes, fences, embellishments. |
| 4 | Bra-ket, reduced diagonal fraction, long division, left scripts, generic big operator. |
| 5 | Align At = and At ., pile and matrix alignment, partition lines, colors, nudges, line spacing, fence alignment, Inline Equation. |
| 6 | The equation's own style, size and spacing definitions (`styles`, `sizes`, `spacing`). |

What an older app does with an equation of the current version:

| App | Result |
|---|---|
| 0.2.0, 0.2.1 | Opens it with its own styles, sizes and spacing. It ignores `functions` and uses its own list of names. When it writes the equation again, it leaves out a table that is the same as its own preferences for new equations. |
| 0.1.0 | Does not open it (it knows version 4). |

The full list of keys is the code: `Sources/MathCore/Model.swift` and `Template.swift`.

## The payload in text

When Preferences > Cut and Copy Preferences puts LaTeX or MathML text on the clipboard with the
equation data, the data goes into a comment in this form:

```
MTRV1B64:<base64 of the JSON>
```

The JSON is the same as above. Edit > Paste in the editor finds the first `MTRV1B64:` in the
text and reads it.

## Read a payload yourself

```sh
swift run mtr dump equation.pdf      # the JSON, where it was found, the page size and the descent
swift run mtr latex equation.pdf     # the equation as LaTeX
swift run mtr mathml equation.pdf    # the equation as MathML
```

A picture copied out of Pages keeps the payload only when Pages copies the original PDF bytes.
`Sources/EditorUI/PagesSelection.swift` lists the pasteboard types where Pages does that.
