# Phase 1 spike scripts

Run each script with `swift <file>`. Each script uses the current folder.

| Script | Function |
|---|---|
| `mkpdf.swift <out.pdf>` | Makes a test equation PDF with metadata in the Info dictionary and in XMP. |
| `clip.swift put <file.pdf>` | Puts a PDF on the pasteboard. |
| `clip.swift get` | Shows the pasteboard types and the PDF metadata. Writes `back.pdf`. |
| `rtfd.swift [shift]` | Puts `eq.pdf` on the pasteboard as an RTFD attachment, with an optional baseline offset. |
| `dump.swift` | Shows the RTF inside the pasteboard RTFD. |
| `dump2.swift` | Shows the Pages `content-language` pasteboard types and compares them with `eq.pdf`. |
| `dump3.swift` | Shows all pasteboard types after a text copy in Pages. |
| `only.swift` | Keeps only the RTFD on the pasteboard. |
