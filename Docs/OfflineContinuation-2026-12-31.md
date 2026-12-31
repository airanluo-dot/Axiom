# Build 63: source checkpoint and recovery

The single target remains **Axiom 0.1.0 Beta 1**. This candidate is not a release.
All 358 original requirement IDs and descriptions are preserved; all final
acceptance states remain pending. Do not publish a tag or installer from this
checkpoint.

## Remote source and validation boundary

The candidate is on `codex/build63-20261231`, based on
`5a6cfb4bdbc826f8834a3a02da75b820722fb3dd` from the independent cloud
continuation. That history contains the complete root Build 61 checkpoint
`521791a560ea8a755100ef4d803242a7c73d5253`, plus the subsequent normal,
student, quadratic-domain, scientific, matrix, collection and centered-conic
work. The main branch was last read at
`1d0745ae81c70933db1561661dfa92bdc8ed5745` (Build 58).
Check all refs again before integrating further work. Never overwrite the
parallel branch or use this document as an instruction to roll it back.

This candidate adds:

- The shared general exact-rational projection at the two normal-distribution
  call sites, with 5000-digit valid-ratio and original-domain controls. Exact
  ordering, endpoint, collapse and underflow checks remain.
- Same-observation verification when adopting a Core ML handwriting candidate,
  plus three synthetic rejection controls for incomplete model execution.
  Original strokes, raw LaTeX, PencilKit nils and explicit correction remain.
- The portable job's invocation of the existing canonical version generator,
  and the native FLINT installation check in the job's printed summary.
- Source-specific recovery records and the original failed native job text.

The earlier parallel commit `f1264497d93a2d7c8da75d09c40c575db068a9d3`
already implements FLINT install-ID replay on a private copy, pinned upstream
source validation, independent pen/model preparation, and the debug app launch
check. Those changes are preserved. A mismatch still fails the job. No original
library is modified by the verifier.

Only `Sources/AxiomVersion/Resources/Version.json` changes version metadata:
0.1.0, beta.1, build 63. Both CI jobs run the unchanged `script/version.py`.
Generated Xcode metadata is ignored by Git and has not been hand-edited.

**No local Swift compilation or product execution has run on this new source.**
The local executor disconnected during integration. Old helper binaries and
their passing receipts cannot validate this candidate. The next independent PR
run must record the actual checkout SHA, source fingerprint, environment and
all individual results. A queued job is not a test result.

## Established earlier evidence

Root Build 61's clean Linux source was local
`4d43219f1fb40c28121b6be009de2cb322ba2bc9`, mirrored with the identical tree
as remote `c42e6c5a22e276947599c12fa30ebf33bd7a2f78`.
Fingerprint:
`8e2f602b8349658ad68cd7ed6cf3159dc4273ce1ebb1bb17dcaf2359667fabb2`.

Its actual checks passed 977 XCTest methods, 65 Swift Testing cases, 24
executable reference suites and the 12 recorded command groups. The exact
projection C checks passed 61/61 and each helper passed 45/45. Its evidence
commit is `521791a560ea8a755100ef4d803242a7c73d5253`; see
[results](Evidence/Build61-ReferenceResults.json),
[raw archive](Evidence/Build61-Validation.zip) and
[commit mapping](Evidence/Continuation-RemoteCommitMap.json).
The 648836-byte archive has 94 members. The initial two test-literal compilation
errors are retained. These are historical Linux results, not current Mac results.

The parallel cloud receipts retain their individual source fingerprints and
raw archives. Their source-specific results must not be added together into a
claim that the new integrated source was fully tested. In particular, neither
a reference-suite count nor the coverage-row count is a completion percentage.

## Original failed Mac job, read back after completion

Run [52904469752](https://github.com/airanluo-dot/Axiom/actions/runs/52904469752),
native job [163786840035](https://github.com/airanluo-dot/Axiom/actions/runs/52904469752/job/163786840035),
checked out `010c6f1d5848c77eeee94d31a0dfeedf2f149509`, the test merge
for the old PR head `e2b3112fe6181ff2296c256c200a914ddcd1ee17`.
It did not test the current candidate.

The first failure was the byte-identity comparison between the build and
installed FLINT libraries, before any of the three new upstream functions ran.
The pen/model preparation steps were then skipped by their default success
conditions. The recognition test host recorded missing files/models and the
original candidate assertion. A separate raster test could not find its fixture.
The packaged recognition path has its own installed resources, so it is a
separate outcome. The absence of an isolated raster PNG caused nine later
diagnostic commands to fail. Two crash collectors each found zero reports.

The original job text is preserved in
[decoded log](Evidence/CloudPR52904469752-NativeJob.log), with the observation
boundary and published artifact metadata in
[readback](Evidence/CloudPR52904469752-NativeReadback.json).
The parallel branch also preserved the downloaded original native and portable
artifact archives. Root's log readback did not itself extract those archives.
Do not infer that all three original Build 55 failure sites had the same cause.

## Local workspace when the executor disconnected

Environment ID: `6a8f43cba5d08191a8c41da9e74fdf39`.
Root repository: `/workspace/scratch/043efd7648fb/Axiom`.

Last successful observations:

- Local branch `codex/build63-20261231`, HEAD `521791a`.
- An unfinished non-fast-forward merge has MERGE_HEAD
  `986acd3a4b73ebabf40b55814bbf213c1c6005c0`.
- Conflict resolutions and the small changes described above were written but
  not all staged or committed. The version generator completed locally before
  disconnection. No subsequent Swift build ran.
- Preserved Build 61 helpers are in
  `/workspace/scratch/043efd7648fb/Axiom-Build61-helpers`, with their source
  manifest. They are comparison material, not Build 63 outputs.

On reconnection, inspect `git status`, HEAD, MERGE_HEAD, staged and unstaged
diffs before any change. Preserve all edits and fetch current main, both
continuation branches and this remote candidate. The remote candidate will
differ from the unfinished local merge. Integrate by ordinary commits/merges;
do not reset, discard files or force-push.

A separate unfinished ordinary-conic experiment exists in
`/workspace/scratch/043efd7648fb/Axiom-conic-algebraic`, branch
`codex/conic-algebraic-20261231`, based on `1e97c960`.
Its only local commit is
`7b4a0b09d010a8c3dcb602b0f64f172cce78bd98`, containing the design note and
old failing baseline. It has **not been pushed or integrated**.
Two additional C++/header files were written and compiled locally, with one
direct C probe returning four intersections for the unresolved rotated
ellipse case. There is no saved full result receipt, Swift wrapper, product
integration, upstream qqbar validation or native acceptance. Preserve and
inspect that work before deciding whether to continue it. Do not describe the
single probe as a finished general-conic implementation.

## Next verification and remaining scope

Follow AGENTS.md: locked native dependencies, SwiftMath verification, complete
Swift tests, actual CLI/MCP builds and all registered reference scripts. Keep
coverage verification and the unchanged original failing fixtures.

On the authorized Apple Silicon/macOS 27/Xcode 27 job, retain independent
dependency, formula, pen, model, parser, debug launch, distribution, moved-helper,
student XCUITest and readback results even if another stage fails. Inspect the
new FLINT installation summary and the complete source-specific receipts.
No Linux result substitutes for those checks.

The student workflow must type or actually recognize/correct the two functions,
display their separate curves, report (-2,0) and (4,6), save and reopen the
document, and read the same document through both helpers. Existing machine
workflow and synthetic pixel controls are not evidence of a successful native
window test. Physical trackpad, accessibility, performance and all remaining
product requirements still require real acceptance.

After each independently verified repair, save evidence and update this
checkpoint. Run `script/release_gate.py` only with honest complete evidence;
its failure is a release blocker, never a reason to remove requirements,
change Beta numbering, or create an empty release.
