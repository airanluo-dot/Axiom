# Supplementary mathematics for a PencilKit nil result

## Subsequent source-specific native execution

Build 72's actual native fraction method and rasterization method passed on clean source `a9ec8d0`. The original XML and exact test IDs are reread in [ModuleMethodReadback.json](Evidence/NativeBuild72-a9ec8d0/ModuleMethodReadback.json). This supersedes the earlier statements below that this supplement had only portable composition evidence. It does not supersede or rewrite the retained Build 58 failures.

The fraction drawing is a single three-stroke, 27-point fixture. The source unchanged between Build 72 and Build 75 still requires an observed fraction candidate, original ink provenance, native model completion when that source is used, and a separately simulated correction after recognition. Complete handwriting UI, broad OCR, physical Mac and current Build 76 acceptance remain pending. Original bundle-case counts below describe the verifier's contract; they are not invented current-run results.

## Evidence motivating this change

[Build 58 native job](https://github.com/airanluo-dot/Axiom/actions/runs/52898681523/job/163767874247)
executed source `1d0745ae81c70933db1561661dfa92bdc8ed5745`. The identified
development host and relocated helpers completed their PencilKit calls. The
original fraction test still failed at `NativeStrokeRecognitionTests.swift:52`:
PencilKit 9 returned nil for the whole drawing and all three actual stroke
subsets. Its original 27 points, groups and empty candidates were retained.

The separately executed formula-drawing path read the native rasterization of
those same points and returned complete raw LaTeX `\frac { 2 } { 3 }` from the
locked offline PP-FormulaNet_plus-L model. The PNG had SHA256
`cd9fd60b087c08c0a7268d535fd992236914e668d6838d38ca3de5af634c878f`.
The two observations have different sources; a successful mathematical model
does not change the nil PencilKit transcript into successful text recognition.

The original artifact has 207 members; the separate log/metadata archive has
five. Their source-specific index, full archive hashes and member hashes are in
[Build58-NativeCIResults.json](Evidence/Build58-NativeCIResults.json). The full
native run passed 967 XCTest cases, while Swift Testing passed 108 of 109; the
one failure was the unchanged fraction candidate assertion. Printed verification
covered six images through two protocols (12 checks), and four single-formula
images received 20 mathematical checks. The separate formula-drawing mode
passed two protocol recognition checks and four mathematical checks for one
drawing. None of these counts is general handwriting, general OCR or UI
acceptance.

## Shared operation

`recognizeStrokes(_:languages:formulaModelDirectory:)` first performs the
existing whole-drawing and stroke-subset PencilKit requests. A parsable native
text result or an existing parsable layout candidate takes priority. Otherwise
the same original `StrokeDrawing` goes through `recognizeFormulaDrawing`, with
its native rasterizer, locked Core ML pack and bounded inference. No reference
formula, repaired transcript, Vision text OCR or external process enters model
input.

The primary `text`, `lines`, `source`, `engineVersion`, `languageHints`,
`sourceDrawing`, `strokeLayout`, `layoutSource` and prior failures retain their
PencilKit meaning. `source` remains `pencilkit-strokes`. The explicit formula
fields `formula` and `formulaDrawing` are not repurposed. Supplementary evidence
is stored in the new optional `handwritingFormula` field:

| Field | Meaning |
| --- | --- |
| `source`, `engineVersion` | Actual supplementary model path and version; candidates explicitly use `coreml-formula-drawing`. |
| `trigger` | `no-usable-pencilkit-math-candidate`. |
| `status` | `candidate`, `review-required` or `failed`. |
| `formula` | Unchanged raw LaTeX, token IDs/strings, termination, model/lock identity, image hash, timing, preparation and model failure. |
| `rasterization` | Actual source canonical JSON identity, native archive identity, original stroke IDs, bounds, scale and PNG/pixel hashes. |
| `candidateIDs` | IDs of the separately sourced candidates actually appended to the primary result. |
| `failure` | Real model/rasterization failure when available; nil PencilKit text is not fabricated into an NSError. |
| `parsingError` | Actual shared-parser error, kept separately from native recognition failures. |
| `notes` | Original formula-path notes and the reason an output still needs review. |

`handwritingFormula` defaults to nil, and old saved results without this field
decode unchanged. Candidates have optional `source` and `engineVersion` fields;
old geometric candidates retain absent fields and `heuristicVersion:geometry-2`.
The supplementary candidate uses `heuristicVersion:coreml-formula-ast-1`.

Only a complete, valid UTF-8, single-region model output within the actual
budget can become a selectable candidate. The shared `MathParser` parses its
raw LaTeX and supplies an expression AST for the structural hint. Candidate
`kind` follows that AST: a division is a fraction, a power a superscript, a root
a radical, a matrix call a matrix, and a piecewise AST a piecewise candidate.
Other parsed expressions use `formula`. The selectable expression keeps the
raw LaTeX unchanged so the adopting workspace can apply its actual function
context. Serializing a default AST could change `a(x)` into multiplication or
change explicit `\sqrt{x}` into an overridable `sqrt(x)` call. No expression is
evaluated during recognition. Every candidate keeps `requiresCorrection:true`.

The recorded existing CLI counterexample is retained in
[Build58-FormulaSourceContext.json](Evidence/Build58-FormulaSourceContext.json):
with a user definition `sqrt(x)=x+10`, the original `\sqrt{4}` evaluates to exact
2 while the rewritten `sqrt(4)` evaluates to exact 14. The record identifies the
retained binary by checksum and distinguishes its declared Build 58 source
from the source checkout under review. It is parser/context evidence only;
native recognition was not run by that read-only check.

The model supplies no character rectangles. Its candidate therefore has empty
`sourceTokenIDs` and `sourceObservationIndices`, retains the original drawing's
stroke IDs, and highlights the whole native ink bounds in the existing layout
coordinate frame. Its raw LaTeX and raster identity remain independently
inspectable. Existing valid native candidates are not replaced.

An unavailable or invalid model leaves the original drawing and PencilKit
evidence correctable, with `status:failed` and the actual error. Incomplete,
multi-region or unparseable output stays in the supplement with
`status:review-required` and no appended mathematical candidate. Cancellation
continues to throw `CancellationError`, including a cancellation returned by
the inference operation itself.

## Model discovery and verification boundaries

Installed App/CLI/MCP calls still find the verified model only inside the normal
bundle resources. The new trailing Swift development parameter defaults to nil;
the machine tool exposes no model-directory argument. Product code does not
read a test model-path environment variable or download a model.

The original native fraction test now explicitly supplies its prepared model
directory, exactly as the existing explicit formula tests do. This changes only
the test dependency connection. Its line 52 fraction requirement and every
original source, grouping, evaluation and user-correction assertion remain.
Additional assertions check supplementary provenance if that path was used.

Portable regression tests replay two byte-exact Build 58 output files under
`ValidationCases/HandwritingFormulaBuild58`; `Source.json` records their source
archive members and SHA256 values. They verify composition, legacy decoding,
preservation and rejection policies, not new inference. Altered malformed,
truncated and precedence controls are explicitly identified as policy tests.
A native missing-model test performs real rasterization and model lookup,
retains the resulting error, and is separate from recognition accuracy.

At the initial implementation checkpoint, native verification was still required. The subsequent Build 72 method execution is recorded above. For each new combined source, use the
documented model preparation and `python3 script/native_swift_test.py --parallel`
with the existing test-only model/fixture/output variables. The actual original
fraction test, relocated CLI/MCP checks and source-specific receipts determine
whether the new path works; replaying the archived output cannot establish it.

`script/test_formula_recognition_bundle.py` keeps its original six-image
12 recognition / 20 mathematical checks and explicit drawing 2 recognition /
4 mathematical checks. It additionally requests the default stroke operation
from both relocated helpers, with only the original drawing and language hint
as input. New receipt arrays count these separately: two
`sharedStrokeRecognitionChecks`, four `sharedStrokeMathematicalChecks` (the
unchanged candidate source's AST and value through each protocol), and two
`sharedStrokeCorrectionChecks`. The explicit edit changes the selected
candidate's denominator only after its original structure and value pass; the
unmodified recognition result remains in the receipt. The verifier introduces
reference mathematics after inference, never in recognition arguments.

The process-isolation diagnostic also records supplementary status/source and
PencilKit's actual whole/group text fields separately. A process exit of zero
remains process-completion evidence, not handwriting accuracy.

The bundle verifier captures image-exchange, per-image validation and printed
mathematics errors independently. A failing image or protocol no longer stops
the other protocol or the explicit/default handwriting modes. The final gate
still requires all original 12 image checks, 20 mathematical checks, two bounded
incomplete checks, and the two separately counted handwriting paths to pass.


## Integrated shared composition verification

Root Build61 ran all seven portable composition checks successfully, including
archived actual Build58 outputs, source-preserving custom-function semantics,
precedence, incomplete output, provenance rejection, real error identity and
cancellation. The explicitly synthetic controls are not model performance
claims. `Docs/Evidence/Build61-TargetedResults.json` preserves the actual source
fingerprint and logs. At Build 61 the original native fraction assertion, packaged default strokes and candidate UI still required a Mac run; later method execution is indexed above. Each new combined source retains its separate native and UI requirements.


The complete integrated Linux sequence now also passes977 XCTest,65 Swift
Testing and24 executable reference suites at the fingerprint recorded in
`Docs/Evidence/Build61-ReferenceResults.json`. Native Mac/UI and full-scope
acceptance are still pending; the prior module-only caveats remain applicable.
