# Swift 6.2 Release component planner checkpoint

## Preserved failure

The original optimized compiler log is preserved byte-for-byte as
[ComponentReleaseOptimizer-Before.log](Evidence/ComponentReleaseOptimizer-Before.log),
with its source boundary in
[ComponentReleaseOptimizer-Before.json](Evidence/ComponentReleaseOptimizer-Before.json).
It was archived in commit `07d169a8f49057e110d89b4586ef40f71326b92d`
at `Docs/Evidence/Cloud-MatrixSampling69/Swift62-Release-before.log`.
The companion sampling receipt identifies workspace source
`91436f020721b4501ebf97203dd367407fec47cb`, fingerprint
`dd6a66dd1c06dbfbac5e5cdec413e003720644868e3241138c694524fe9d4d79`.
The compiler log does not independently embed that Git identity. Its affected
planner blob is exactly `a7f8f091f1cc80a952e59e7f8baff5d6f65c0b73`
in both that source and strict base
`0db7e9fb33459536316d4bfac8832db8e9a983ea`.

Swift 6.2, targeting Linux x86_64 with optimization `-O`, terminated with
signal 6 in CopyPropagation for the nested `Optional.map` closure in
`ComponentPlanner.listCall`, line 1219. The sampling receipt's successful
Debug helpers are separate evidence and do not establish a successful Release
build. The already recorded crash is not rerun.

## Historical isolated candidate

Only the scalar-collection shape guard changes: a short-circuiting loop checks
that each item has a leaf and that its node kind is scalar. It retains the
original unsupported error, order, empty-collection behavior and subsequent
materialization. The check still inspects structural metadata; it does not
evaluate collection values, unselected branches or native callbacks.
The optimizer remains enabled and the compiler/platform are unchanged.

The isolated branch starts from the strict base above. Its version remains
Build 68, as recorded by that base; this is not a release or a replacement of
the archived Build 69 provenance. Public coverage, version and release policies
are not changed.

## Original isolated verification

`.github/workflows/component-release.yml` uses the original Swift 6.2.0 Ubuntu
container pinned to its amd64 manifest digest, pinned Actions, native dependency lock and cache. Before Swift it
runs `python3 script/build_native_math.py --check` and
`python3 script/verify_swiftmath.py`. It then builds both actual products:

```sh
swift build -c release --jobs 2 --product axiom
swift build -c release --jobs 2 --product axiom-mcp
swift test -c release --parallel --jobs 2 --filter 'ComponentEvaluationTests|ComponentCancellationTests|ConditionalComponentShapeTests|NestedConditionalComponentShapeTests|LazyListComponentTests|LazyListControlTests|CollectionShapeTests' --xunit-output artifacts/component-release/Tests.xml
python3 script/test_list_control_reference.py --binary-dir .build/release --output artifacts/component-release/ListControl.json
python3 script/test_conditional_component_shapes.py --binary-dir .build/release --output artifacts/component-release/ConditionalShapes.json
python3 script/test_nested_control_shapes.py --binary-dir .build/release --output artifacts/component-release/NestedShapes.json
python3 script/test_collection_control_shapes.py --binary-dir .build/release --output artifacts/component-release/CollectionShapes.json
```

All six original XCTest source files (61 methods across seven classes) and
all four original fixtures/checkers remain unchanged. The four interface
suites contain 32, 7, 6 and 19 cases respectively: 64 per interface.
`CollectionShapeTests.testUnselectedPositionsNeverStandInForAnActualListArgument`
already exercises reductions over changing-length lists and rejection of
non-scalar collections. Existing cancellation, eager-argument, masking and
shape tests retain their original assertions.

The workflow requires the exact checkout SHA, only the permitted product
difference, unchanged input blobs, real Release helper hashes, all 61 unique
XCTest identities with finite elapsed times and no skips/failures, and all
fixed CLI/MCP outcomes. It records build outcomes, actual source fingerprints
and helper hashes; independent checks continue after another check fails.
Raw logs, XML and protocol transcripts are retained in
`artifacts/component-release` and its source-bound artifact.

## Integrated result

[4db8011 ran in a separate workflow](https://github.com/airanluo-dot/Axiom/actions/runs/52979712996/job/164035603312).
It stopped before compilation because the container supplied Swift 6.2.4
while the script required exactly 6.2.0. No product result can be attributed
to that run. Its workflow and collector are [archived](Evidence/ComponentRelease-4db8011/)
with the original unchanged-source assumptions and historical commit.

The combined branch already used the equivalent enum pattern match from
[d57ab1b](https://github.com/airanluo-dot/Axiom/commit/d57ab1b2df1c984395716cb6538076c7f92b0072).
The 6.2.0 optimized CLI and MCP builds succeeded and the separate debug
filter passed 61 methods, including an additional dynamic-reducer control.
[Receipts](Evidence/Cloud-OptimizedComponents69.json) link the actual helper
hashes and retained tests. The main verification workflow directly exercises
both optimized helpers, including precision, linear algebra and dynamic lists.
The [trial policy](ReleaseValidation.md) remains unchanged.
## Original isolated toolchain check

Run [52979712996](https://github.com/airanluo-dot/Axiom/actions/runs/52979712996),
job [164035603312](https://github.com/airanluo-dot/Axiom/actions/runs/52979712996/job/164035603312),
used source `4db801168baa949c0b747b573d430ed90d16fd3e`. The existing
`swift:6.2-noble` tag supplied Swift **6.2.4**, and the unchanged strict
toolchain identity check failed. Dependencies, both product builds, XCTest
and all protocol checks were skipped; this is zero executed product tests,
not a second observation of the optimizer defect. The original job log and
failure receipt are retained under
`Docs/Evidence/ComponentReleaseOptimizer-ToolchainMismatch/`.

The follow-up fixes the environment identity only, using
`swift:6.2.0-noble@sha256:ff6b4a90306fb98099c55f0e89cb913a705924e8f51a322758122f113be02e4c`.
The [official historical tag declaration](https://github.com/docker-library/official-images/blob/7c271fc25570acca0e9609a5a4e40afe4bdd4931/library/swift),
[amd64 image receipt](https://github.com/docker-library/repo-info/blob/9aedd7a873e59d856fd6f9545ce4839dcce684d1/repos/swift/remote/6.2.0-noble.md)
and [Swift Dockerfile](https://github.com/swiftlang/swift-docker/blob/a2edace54d7f529917ec0c67a226655da7147586/6.2/ubuntu/24.04/Dockerfile)
identify the original `swift-6.2-RELEASE` distribution on Ubuntu 24.04.
The exact runtime check remains required; no compiler upgrade is used to
claim the source fix. Source identity is now written before that check so
a future mismatch still retains the observed toolchain. No product,
test, fixture, tolerance or optimizer setting changed in this follow-up.

## Independent Release evidence replay

The isolated branch archived its original inputs and the two actual Release
helper builds. The new checker verifies the original XML identities and the
64 original list and component requests against the retained transcripts.
See [the archived outcome](Evidence/ComponentReleaseOptimizer-After/Readback.json)
and [the corrected reader](Evidence/ComponentReleaseOptimizer-GateRepair/Readback.json).
Use `python3 script/test_component_release_evidence.py` to verify the saved
records. This replay does not compile or execute new product inputs.

The archived 61-method XML is checked against the original six declarations
stored in `Evidence/ComponentReleaseOptimizer-After/OriginalTests`. Both Git
blob identity and SHA-256 must match the original recorded values. Current
tests, including newer methods in CollectionShapeTests, run independently.
