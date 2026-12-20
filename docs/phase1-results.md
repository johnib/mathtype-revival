# Phase 1 results: inline PDF in Pages

Test date: 2026-12-20. macOS 27.3, Pages (Creator Studio). Body text Times New Roman 12 pt.
Test equation: `x² + y`, 28 × 14 pt PDF, descent 3 pt, metadata in the PDF Info dictionary and in XMP.
Scripts: [../spikes/phase1](../spikes/phase1).

## Results
| Test | Result |
|---|---|
| Paste a PDF only (`com.adobe.pdf`) | It fails. Pages makes a free picture: "Move with Text", wrap "Automatic", 12 pt spacing. It is not inline. |
| Paste RTFD with the PDF as a text attachment | It works. The picture goes inline at the cursor. |
| Size | It is correct. The picture stays 28 × 14 pt and stays vector. |
| Baseline | It is not correct. Pages puts the bottom of the picture on the text baseline. The equation sits too high by its descent. |
| RTF baseline shift (`\dn6`) in the pasted RTFD | Pages ignores it. Pages also ignores it in its own RTFD. |
| `NSTextAttachment.bounds` with a negative y | Pages ignores it. |
| Format > Text > More Text Options > Baseline Shift = −3 pt on the picture character | It works. The equation sits on the baseline. |
| Baseline Shift through AppleScript | It is not possible. The Pages dictionary has no such property. |
| Copy the picture out of Pages: `com.adobe.pdf` | Pages makes a new PDF. The metadata is lost. |
| Copy the picture out of Pages: `com.apple.apps.content-language.resource-<sha1>` | This type contains the original PDF, byte for byte, with the metadata. |
| Copy the picture as text out of Pages | Pages writes `com.apple.iWork.TSPNativeData` and `com.apple.iWork.TSPData.*`. One TSPData item is the original PDF. Its RTFD has only a PNG. |

## Effect on the design
```
paste RTFD ─► inline ✓
   │
   ▼
baseline high ✗
   │
   ▼
set Baseline Shift
through Accessibility ─► ✓
   │
   ▼
copy out ─► original PDF ✓
```

- Insert: put RTFD (PDF attachment) and PDF on the pasteboard, then send Cmd+V.
- Baseline: after the paste, select the picture character (Shift+Left). Set Baseline Shift to −descent through the Accessibility API.
- Edit again: select the picture, send Cmd+C. Read the PDF from the `content-language.resource-*` type or the `TSPData.*` types. Read the equation data from the PDF metadata.

## Open items
- Make the Baseline Shift step reliable through the Accessibility API, not screen clicks.
- Find if a hand-made `com.apple.iWork.TSPNativeData` paste can carry the baseline shift. It is a private format, so it can break with a Pages update.
- Test with other body fonts, sizes, and line spacing. Done: see [phase3-results.md](phase3-results.md).
