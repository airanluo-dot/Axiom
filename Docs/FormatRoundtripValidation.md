# Cross-protocol file interchange

This independent checkpoint starts from main-history integration
`1f31929598a095a81a9f67bbf07326430d7232d2`. It retains all existing format
adapters and changes no product implementation. Local execution is unavailable;
the focused Linux workflow must run the actual helpers before any outcome is
recorded.

## Boundaries and fixed inputs

The existing JSON, Markdown, LaTeX and Content MathML export paths preserve the
complete workspace in their declared editable representations. CSV/TSV exports
one selected table. SVG exports a rendered graph and explicitly reports that it
is not a complete editable workspace. PNG, PDF and SVG imports embed original
bytes as image blocks; preserving those bytes does not demonstrate native
rendering, formula recognition or an editable mathematical image.

`Docs/ValidationCases/FormatRoundtrip.json` supplies fixed UTF-8 tables,
foreign text and small original image/document assets. The Python generator
creates only original input PNG/PDF fixtures. It never manufactures output
instead of invoking Axiom. The actual graph SVG is produced by the shared
product exporter and its stored coordinates are independently checked against
the supplied parabola.

The 60 cases exercise both CLI-to-MCP and MCP-to-CLI file exchange: complete
documents with and without expression blocks; table headers and cells containing
a literal leading U+FEFF, leading combining marks, quotation marks, CRLF,
canonical-equivalent but scalar-distinct text, and empty fields; independent
foreign CSV/TSV; original attachment names/MIME/data; and noneditable graph
metadata. Every required operation phase, raw reply, file bytes, SHA256, source
identity and executable/resource identity is retained. A failure cannot turn
into a passing roundtrip by omitting the import or reopen phase.

CSV and TSV output is also parsed with Python's independent standard-library
CSV reader using UTF-8 and an optional file BOM. [RFC 4180](https://www.rfc-editor.org/rfc/rfc4180.html)
documents comma and double-quote syntax and the distinction between file
records and escaped field content. The existing UTF-8 table contract requires
preserving Unicode data; punctuation adjacent to a combining mark must not
disappear from the file syntax because it shares a displayed grapheme.

## Before-fix probes

Source inspection identified two potential codec boundaries, which still need
actual executable evidence: an unquoted first header U+FEFF may be consumed as a
file BOM; scanning CSV syntax as Swift Character values may combine punctuation
with an adjacent Unicode mark. The baseline workflow keeps these probes and all
controls unchanged. No failure has yet been asserted from an actual run at this
checkpoint.

## Native pending

PNG/PDF rendering, original asset decoding, PDF page/text fidelity and pixel
checks require real macOS Core Graphics, ImageIO and PDFKit. Native autosave and
external-file coordination require the real document UI. None is inferred from
Linux file-byte preservation. A dedicated native verification script will be
provided separately for the next authorized Mac integration; this branch does
not trigger a full native build.

All 358 requirement identities and final acceptance remain intact and pending.

## Combined file results after e53f40a

The unmodified fixture gave 38/60 on the incoming helper baseline. All
22 failures concerned a quoted or unquoted Unicode table, an initial U+FEFF
header, or a one-cell empty row. Swift grapheme segmentation grouped CSV
punctuation with following combining marks, and an unquoted first U+FEFF
looked like the file signature. The table codec now recognizes delimiters
and doubled quotes in the Unicode scalar stream. Only the first file marker
is consumed. An actual leading U+FEFF and a lone empty field are quoted.

The [source-specific results](Evidence/Cloud-FileRoundtrips.json) record
60/60 across both actual adapters. The archive holds the prior failure
transcripts and files as well as the successful files, Swift tests and
a separate generated UTF-8 comparison against Python's CSV reader and
writer. The generated comparisons include repeats in both directions and
formats. The asset checks preserve original SVG, PNG and PDF bytes. Their
native appearance, editing interactions and accessibility need Mac review.
