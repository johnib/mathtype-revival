# mathtype-revival

A MathType take for today: a native macOS equation editor for Apple Pages, with the classic MathType 6.x workflow.

Press Cmd+E in Pages. Build the equation with palettes and the keyboard. Close the window. The equation goes inline in the text as a sharp PDF picture. Select it and press Cmd+E to edit it again.

Status: Phase 1 (feasibility test) is done. Phase 2 (editor): linear math with Math auto styles, Edit > Copy as an inline PDF (M1).

## Build

```
swift build
swift test
scripts/bundle.sh && open build/MathTypeRevival.app
```

The app lives in the menu bar. Choose New Equation to open the editor.

CLI: `swift run mtr render eq.json out.pdf` (or `.png`) and `swift run mtr dump in.pdf` (payload JSON and descent).

- [Specification](docs/spec.md)
- [Phase 1 results](docs/phase1-results.md)

This project is not related to WIRIS or Design Science. MathType is a trademark of its owner. This project uses no code, fonts or artwork from MathType.
