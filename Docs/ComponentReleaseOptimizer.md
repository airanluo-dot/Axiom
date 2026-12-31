# Swift 6.2 Release component planner checkpoint

## Actual optimized result and verified evidence correction

Source `a77a6cb92fda44ef5cf4b080af5f65e0db201ff3` completed both actual
Swift 6.2.0 Release helper builds, all **61 original XCTest methods**, and
**64 fixed cases per interface** (32 list-control, 7 conditional, 6 nested,
19 collection shapes). No original product assertion failed or was skipped.
The original Actions job still has a **failure** conclusion: the new evidence
collector misparsed two same-line `@MainActor` declarations. Its original
failed report is retained; no successful overall run is claimed.

The compiler/semantic evidence is complete in
[ComponentReleaseOptimizer-After/Evidence.zip](Evidence/ComponentReleaseOptimizer-After/Evidence.zip),
with source identity, original XML, failed aggregate report and independent
readback under [Readback.json](Evidence/ComponentReleaseOptimizer-After/Readback.json).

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

## Candidate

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

## Required actual verification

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

**Initial pre-run record:** the first candidate was prepared before the new
compiler/tests ran. The actual completed result is recorded above and below. This focused check does not execute macOS, physical
acceptance or the complete release gate. All 358 original acceptance items
remain subject to the full product requirements.

## First CI attempt: mutable image tag rejected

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

## Completed source-bound run

[Run 52980438537](https://github.com/airanluo-dot/Axiom/actions/runs/52980438537),
[job 164038008469](https://github.com/airanluo-dot/Axiom/actions/runs/52980438537/job/164038008469),
tested source `a77a6cb92fda44ef5cf4b080af5f65e0db201ff3` with fingerprint
`0c832ba88f79290cce149ae88079d897eddebbf2e895270c496da8800509b605`
and a clean checkout. The only product difference from strict base 0db is
the planner guard (blob `6d4685b16549f5eced5e7e36156a6a5d730ccfe0`).
Both dependency checks passed before Swift. Actual CLI and MCP Release builds
completed in 235.14 and 1.84 seconds. The helpers report the unchanged Build 68.

The actual helper SHA256 values are:

- CLI: `14ee04b0f2b570237f6bb380d567626c7736ba5adbb496c6b54de19b424a7ace`.
- MCP: `24a1e712e47ee48b8227d3fadec75d16df8a52164fa12983837c6bbbcd568eee`.

The original XCTest XML is 10,138 bytes, SHA256
`52793d08a0491fc636ea21983fc7a317d65eda1a297e45fc048792a07db4b988`.
An independent SAX read found exactly 61 distinct expected methods, finite
nonnegative elapsed times, and no failure, error or skipped element. Both
cancellation methods actually executed. The companion Swift Testing XML has
zero cases and is not counted as an additional passing suite.

All four original interface scripts ran with `--binary-dir .build/release`,
verified the same source and helper bytes before/after, and reported no
verification issues. Their complete raw replies, inputs and independent
expectations remain in the unchanged inner ZIP. Its 18 members were checked
against every original byte count and SHA256. The ZIP is 60,481 bytes, SHA256
`35bf7e21cd2e6831711eb01fa17bf9a5a83aed73670d1f8df580692f6f556dcd`.
The official outer Actions artifact is separately identified in Readback.json;
it was not downloaded wholesale and is not conflated with this inner archive.

The collection failure was caused by anchored Python patterns that missed
`@MainActor final class ComponentCancellationTests` and
`@MainActor func testCancellationDuringADemandedCallbackDoesNotReturnPartialResults`.
The corrected collector searches declaration boundaries while retaining the
exact original method set, required count, timing and zero-skip/failure gates.
Its `--check-xunit PATH` mode validates saved XML without building or executing
the product. The original false aggregate result is unchanged. The separate Python-only verification below has now passed.

The later parallel commit
`d57ab1b2df1c984395716cb6538076c7f92b0072` adds equivalent leaf-pattern spelling,
extra dynamic-empty-list tests and precision/linear reference-script options.
Those additions were not executed in this source checkpoint. Main-thread
integration retains their effective tests/options while choosing one guard.
This result does not establish Mac or physical acceptance, complete the 358
requirements, or permit a Beta release.

## Corrected collector: actual saved-evidence verification

The corrected collector and replay checker were actually executed from
`3e664d997a7ec6736294488abfe281a60719c66e` in
[run 52984164885](https://github.com/airanluo-dot/Axiom/actions/runs/52984164885),
[job 164050406278](https://github.com/airanluo-dot/Axiom/actions/runs/52984164885/job/164050406278).
That job succeeded. Its original log, printed JSON and exact source boundary
are retained in
[ComponentReleaseOptimizer-GateRepair](Evidence/ComponentReleaseOptimizer-GateRepair/Readback.json).

The real saved XML matched all 61 original methods, including the attributed
class and method. Fourteen separate corrupted copies were rejected: missing,
duplicate, foreign or renamed identities; skipped/failure/error elements;
missing, NaN, infinite or negative times; no test cases; malformed XML; and
a missing file. The original inner ZIP and all 18 members matched their
original hashes. Each of the 32/7/6/19 saved CLI and MCP results was checked
again with the unchanged original fixture and reference checker.

This job ran **no Swift and no helper executable**. It validates evidence
handling, not another set of product test executions. The original product
job remains a recorded failure from its collector bug, while its original
product builds, XCTest and interface checks retain their actual successful
results. The saved-evidence checker intentionally binds the original a77
test/checker blobs; it is not a general full-suite gate after new d57 tests
are added. The isolated product workflow and the evidence replay can be
inspected without changing the full native/release gates.
