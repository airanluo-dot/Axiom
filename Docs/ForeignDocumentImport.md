# Foreign document import and editable scope

## Confirmed Build 51 failures

The actual Build 51 CLI imported `\[f(x)=x^2+1\]` followed by `\[f(3)\]`
successfully, but stored the declaration as `(f(x) = ...)`. That outer grouping
prevented the workspace declaration reader from recognizing `f`; evaluation
reported an undefined parameter and an unknown function. The ordinary AST
serializer was valid for an expression, but insufficient for a document binding.

The same import also collapsed standard `\sqrt{4}` and the ordinary call
`\operatorname{sqrt}(4)` to identical source. An actual `document.edit` that
repaired only the accompanying `sqrt(t)=t+10` declaration made both calls return
14. A standard radical must remain 2 while the user call remains 14.

Foreign Markdown import split all `$$` occurrences without considering code.
The actual input `Before`, a fenced `text` block containing `$$1+2$$`, and
`After` became three blocks, including a live expression that evaluated to 3.
The author had supplied a code example, not a calculation block.

Original requests, responses, fixture files, executable SHA256 and actual version
are preserved in [the Build 51 scope audit](Evidence/Build51-Scope-Audit.json)
and its [raw evidence archive](Evidence/Build51-Scope-Audit.zip). The archive
retains `artifacts/build51-scope/documents/Results.json` and
`BuiltinIdentityAfterDeclarationRepair.json` at their original paths. They are
before-fix execution receipts, not evidence that the new implementation has
passed native acceptance.

## Focused implementation

`ForeignDocumentFormats` continues to use the shared `MathParser`. It collects
declaration names before parsing all LaTeX displays, so references and function
bodies retain the document's scope. When the parsed top-level equality is an
existing valid workspace declaration, its editable source keeps the declaration
head without an outer equality group. Coordinate equations retain the existing
graph semantics. Original prose and unsupported display source remain notes.

Explicit radical, indexed radical, matrix and absolute-value notation retain
their builtin identity. Ordinary function calls retain user dispatch. This is
only parse context and source preservation; the importer does not install dummy
functions or execute TeX. Declaration bodies are evaluated later by the same
workspace engine. Cancellation remains cancellation, rather than being converted
into an unparsed note.

Markdown import and native math notes share `MathNoteTokenizer.codeRanges`.
Backtick and tilde fences use their actual marker lengths, closing-fence rules
and UTF-16 ranges. An unfinished fence protects the remaining source. Matched
inline backtick spans remain literal, including spans containing shorter runs.
Regions are consumed in source order: an existing multiline inline-code span
can close on a line-start backtick run, without that closing run being mistaken
for a new unfinished fence. A real fence encountered first owns its body and
ignores inline-looking runs within it.
Only unescaped `$$` outside these regions creates an expression block. Unclosed
display math outside code remains an explicit import error. Inline math, prose
and literal code retain their note source. This is the math/code boundary needed
by Axiom's note grammar, not a claim to implement the complete CommonMark layout
and extension specifications.

The complete embedded-document import paths for JSON, Axiom Markdown, LaTeX and
MathML are unchanged. New regression inputs retain the original ten-block audit
scope: user functions and explicit builtins, degree angle mode, notebook columns,
seed, action configuration, table cells, styles and exact embedded asset bytes.
CSV/TSV still exports one selected table; SVG remains a rendered artifact.

## Unknown workspace JSON fields

The audit also supplied deliberately nonconforming JSON with extra top-level
and block properties. `Schema/workspace.schema.json` disallows those properties,
but the synthesized Codable reader accepted the input and omitted them from its
returned document. No legitimate schema property was lost in the four-format
roundtrip audit. External tools must not receive a successful lossless-import
claim for fields that were discarded.

`DocumentCodec` now inspects original input keys after its existing Codable and
`validated()` checks succeed. `WorkspaceDocumentFields` compiles the field
structure of the canonical, offline bundled workspace schema once into an
immutable Sendable shape. It follows the schema's local references, object
properties, array items, the open variables dictionary, and its nullable camera
object alternatives. Unknown fields, including fields whose value is null,
are rejected with a JSON path before a document can be returned or saved.
`JSONValue.decode(WorkspaceDocument.self)` routes complete inline machine
documents through that same codec, so edit, evaluate, export, save and session
inputs cannot bypass this check. Other Codable types retain their prior reader.

This is a field-name check, not a complete JSON Schema validator. It does not
replace Codable types, required values, version handling, range checks or
dependent mathematical validation. Known optional null values retain their
existing decoding behavior. A future schema version still reports the existing
unsupported-version error first. The published schema and the accepted field
names are not copied into a separately maintained whitelist.

Focused regressions cover unknown keys at every current structured workspace
location, including nested chart, camera vector/orientation, slider, interaction
and action state; unknown nulls; arbitrary variable keys; known optional nulls;
error precedence; cancellation and concurrent reads; actual shared Automation
import/edit/evaluate/export/save calls; and unchanged decoding of other types.

The initial unified Build 52 run passed 825 XCTest cases, but an existing Swift
Testing note case failed for a multiline triple-backtick span starting after
ordinary text and closing at the start of a later line. The original test and
failure evidence remain intact. The source-order correction above adds that
same input and its display-math import counterpart without changing the old
assertion; the corrected rerun passed as recorded below. Portable CLI results do not verify Finder,
drag and drop, native autosave, image/PDF rendering or physical notebook editing.
Existing acceptance states remain intact.

## Executed Build52 verification

The final shared run passed 826 XCTest and 58 Swift Testing, including original
math-note assertions and the new import/field checks. The first run's one
pre-existing cross-line code-span failure is preserved with its unchanged
assertion and corrected source-order scan; it is not hidden by the final result.
Actual CLI and MCP passed all 68 scope cases, including the new 17 section/import
boundaries, and 14 recomputations using each protocol's returned document and
unaltered imported expression source. The existing ten-case formula-binding
interchange suite also passed. See `Evidence/Build52-ReferenceResults.json` for
raw evidence and exact source/binary identity. No native file/UI acceptance is
inferred from these portable checks.
