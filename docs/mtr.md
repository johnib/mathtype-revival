# mtr reference

`mtr` is the command line tool of MathType Revival. It renders, inspects and converts
equations. It reads an equation as the app's JSON, or from the payload of an equation PDF
that the app or `mtr` wrote.

The release app carries it in `MathTypeRevival.app/Contents/MacOS/mtr`; the Homebrew cask
links it onto the PATH with its man page (`man mtr`) and bash and zsh completions. From a
checkout: `swift run mtr <command>`.

## Commands

| Command | What it does |
|---|---|
| `mtr render <eq.json> <out.pdf\|out.png>` | Lays out the equation JSON and writes a PDF (with the payload) or a PNG (4x). It uses the styles, sizes and spacing in the JSON (`styles`, `sizes`, `spacing`), and the factory ones for what is not there: the preferences of the app are not read. The output extension selects the format. Prints the path, and for a PDF the size in points and the descent. |
| `mtr dump <in.pdf>` | Prints the payload JSON of an equation PDF. The source, the page size and the descent go to standard error. |
| `mtr latex <eq.json\|eq.pdf>` | Prints the equation as LaTeX (math mode, no `$`). |
| `mtr mathml <eq.json\|eq.pdf>` | Prints the equation as presentation MathML. |
| `mtr --version` | Prints `mtr <version>`, the same version as the app. |
| `mtr help`, `mtr -h`, `mtr --help` | Prints the usage. |
| `mtr <command> -h`, `mtr help <command>` | Prints the usage of one command. |

An input can be a file or a pipe, and `-` is the standard input (`./-` is a file with that name).

Output goes to standard output; errors go to standard error, as `mtr: <message>`. `latex` and `mathml` use the
function names in the JSON (`functions`), else the factory list.

## Exit codes

| Code | Meaning |
|---|---|
| 0 | Done. |
| 1 | An input could not be read or decoded, a PDF has no equation payload, or the output could not be written. |
| 64 | Usage error (`EX_USAGE`): an unknown command, a wrong number of arguments, or an output that does not end in `.pdf` or `.png`. The usage goes to standard error. |

## Examples

```sh
mtr render eq.json eq.pdf     # wrote eq.pdf 41.2 x 30.5 pt, descent 9.1
mtr latex eq.pdf              # \frac{x}{2}
mtr dump eq.pdf > eq.json     # the payload JSON, for mtr render
mtr dump eq.pdf 2>/dev/null   # only the payload JSON
cat eq.json | mtr latex -     # from a pipe; also mtr latex <(cat eq.json)
```

## Files

- `share/man/man1/mtr.1`: the man page (`mandoc -T lint` checks it).
- `share/completions/_mtr`, `share/completions/mtr.bash`: zsh and bash completions.
- `Tests/MtrTests`: tests that run the built `mtr`.
