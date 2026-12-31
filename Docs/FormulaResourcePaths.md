# Formula model resource paths and the Build 52 native interruption

## Observed packaged failure

The actual Build 52 relocated app passed signing, native helper relocation and
launch checks. Its first seven formula-image CLI requests then returned
`formula.load-local-model` failures with `Formula resource escaped its local
directory.` No formula prediction result was reported for those requests.

The original receipt is preserved in
`Docs/Evidence/Build52-Native-CI.zip`, entry
`artifacts/formula-recognition-bundle/Results.json`. The archive is 1,494,732
bytes with SHA256
`9725066e11a83632db9dcff0eba01f749a21439db373b71a80b4314471f179c3`.
It records the actual app under `/private/tmp/axiom-formula-relocation-…`,
the Build 52 executable identity and every original request/response.

The thrown guard was the final inventory check. The loader had already
checked the pinned lock, manifest, payload sizes and all listed payload
SHA256 values. That observation distinguishes this failure from a missing or
corrupt model pack; none of those validations is removed by the fix.

## Cause and bounded repair

`locate` normalized the root URL, while the inventory loop compared each
enumerated URL's unnormalized `.path` to that root using a textual prefix.
The two spellings can differ for the same existing Darwin filesystem object.
Apple explicitly documents that
[resolvingSymlinksInPath](https://developer.apple.com/documentation/foundation/nsurl/resolvingsymlinksinpath)
may remove an initial `/private` component when the resulting existing path
denotes the same file. The
[directory enumerator](https://developer.apple.com/documentation/foundation/filemanager/enumerator(at:includingpropertiesforkeys:options:errorhandler:))
does not resolve symbolic links encountered while enumerating.

`FormulaResourceDirectory` now applies the same filesystem normalization to
the root and enumerated children and compares complete path components. A
sibling such as `pack-other` cannot satisfy the boundary of `pack`. Relative
inventory names are derived from the verified component suffix, so no raw
prefix character count is used.

The selected root may use a system or parent alias, as before. Each manifest
child component is checked with its actual filesystem attributes **before**
reading the file. A symlink inside the pack is rejected even if its target is
inside the same pack. Enumeration separately rejects symlink entries before
normalizing child URLs. Traversal names, duplicate records, size budgets,
pinned hashes, compiled model requirements, unknown/missing inventory files
and configuration checks remain enforced. No arbitrary replacement model
directory is introduced into the CLI or MCP interface.

The filesystem helper has six portable test methods covering a real root
alias, Unicode/escaped filename characters, sibling-prefix escapes, invalid
manifest components, internal file/directory symlinks, an outside symlink,
unknown/missing files and cancellation. A seventh macOS-only method exercises
`/private/tmp` and `/tmp` in both directions. A separate native test copies the
actual locked compiled model pack, validates its complete hashes through both
aliases, then checks that an extra file and an internal symlink still fail.
Its raw paths and diagnostics are written to
`artifacts/formula-recognition/resource-private-tmp-alias.json` when executed.
The existing same-size corruption test is unchanged.

The coordinated Build54 run passed all six portable methods inside the complete
839 XCTest and58 Swift Testing run, with zero failures/errors. The actual CLI/MCP
interface and complex reference checks also passed. Exact commands, source
fingerprint and original logs are in `Docs/Evidence/Build54-ReferenceResults.json`.
The Darwin-only alias and actual compiled pack tests still require Mac execution.
The unchanged relocated CLI/MCP formula harness remains the decisive test of
default resource discovery in the actual packaged installation.

## Separate unfinished inference tests: evidence, not an assumed cause

The original native log reports the `AxiomRecognitionTests.xctest` testing
helper exiting with **signal 5 (SIGTRAP)**. The Recognition section contains
41 started tests and 39 finished tests. The two unfinished tests are:

- `nativeFormulaBackendRunsOriginalSixImagesAndPreservesReviewBoundaries`
- `nativeFormulaDrawingUsesArchivedStrokesAndKeepsRawModelEvidence`

The latter emitted the original 3-stroke/27-point input, its native PKDrawing,
its 304×452 derived PNG and the rasterization record. The PNG SHA256 is
`630b369637ca2dcbb0f5c0dcbbdc0b0d923ed031b56824af673ebb94fd983651`;
the PKDrawing SHA256 is
`ab3d91be1956267490eb76c9100152ea81e493b09ef903477374436dbb8ab671`.
Neither inference test emitted a completed formula result or its catch-path
failure record. The original six images and their assertions remain intact.

The same log contains `IOServiceMatchingfailed for:
AppleM2ScalerParavirtDriver`, but includes no native crash stack or evidence
that establishes that message as the trap's cause. A signal-5 interruption
does not establish OOM, a timeout, or a successful prediction. The original
PencilKit fraction candidate test separately completed with its existing
strict assertion failure; the two printed Vision tests completed successfully.

The log SHA256 is
`f5c6fced3f1cb7091a270a310ac9958ab73d9eef890bacc17d8620e32a03281f`.
The next native diagnosis needs the actual DiagnosticReports crash stack or
an isolated rerun of the two unchanged inference tests, with their original
inputs and model. `CoreMLFormulaRecognition` already serializes model loading
and prediction in one actor method without suspension points, so overlapping
calls to that actor must not be assumed to be the cause merely because the
test runner uses `--parallel`. The path repair does not claim to resolve this
separate process interruption.
