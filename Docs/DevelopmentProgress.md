# Axiom development continuation

## Current checkpoint

- Target: **Axiom 0.1.0 Beta 1**, `v0.1.0-beta.1`; **unreleased**.
- Branch: `main`; numeric build: **40**. The only version source is
  `Sources/AxiomVersion/Resources/Version.json`.
- Restored source commit: `a13a8a105b863f65ab48b220f55c552b7e15feb4`
  (Build 39), independently confirmed against the remote `main` ref on
  2026-12-31, Asia/Shanghai. This is a continuation of the existing project.
- To identify the exact latest checkpoint, run `git log -1 --format='%H %s'`
  and `git log -1 --format='%H %s' -- Docs/DevelopmentProgress.md`.
- The complete scope remains **358 requirements** in `Docs/Coverage.json`.
  All 358 still require full acceptance; no installer release is authorized
  by a source checkpoint or a successful subset of tests.

## Recovered implementation and actual evidence

The existing tree contains the shared parser, exact/high-precision arithmetic,
symbolic and numerical calculus, statistical models, 2D/3D geometry and plots,
typed workspace evaluation, open documents, CLI/MCP/App Intents, native formula
editing, notes, sliders, interactions and offline recognition adapters. Preserve
these implementations and their regression tests; do not restart from README.

| Evidence | Actual result | Implication |
| --- | --- | --- |
| [Build 39](https://github.com/airanluo-dot/Axiom/actions/runs/52820608243), portable job `163505100557` | Compilation failed: `SimulationSeed.key` omitted the new `MathValue.geometry` enum case | Native job was skipped; this is not native acceptance |
| [Build 38](https://github.com/airanluo-dot/Axiom/actions/runs/52816173880), native job `163491336703` | 591 XCTest cases ran; two later Swift Testing OCR fixtures failed with Vision E5 model compiler error `e5rt_e5_compiler_compile failed (11)` | Recognition remains blocked in that runner environment; do not suppress these failures |
| Build 40 source checks | `python3 script/version.py`, `python3 script/check_repository.py`, `git diff --check` passed before checkpoint | Metadata/schema/source formatting only; Swift results must come from CI |

Build 40 restores the missing typed geometry branch using the same deterministic
JSON encoding used for other structured values. A regression exercises geometry
arguments to a user function containing `random`, document-value serialization,
different geometry parameters, and typed singleton sampling/shuffling. Its Swift
execution is pending the checkpoint's CI run; it is not pre-marked as passed.

## Native dependency migration in progress

At recovery, local uncommitted work existed in `Sources/AxiomMath/BigInteger.swift`
and `Sources/CNativeMath/`. It implements a GMP C ABI but was not yet a complete
package dependency. It is preserved as development work and is **not** claimed
as linked or accepted in Build 40. The tracked Build 40 package still uses its
previous validated Swift arithmetic until a complete dependency change lands.

Work in progress:

1. Pin and build GMP/MPFR with actual native calls, source hashes, licenses and
   reproducible ARM64 packaging. Evaluate SymEngine separately from domain and
   user-function semantics; retain those proven Axiom layers.
2. Evaluate and integrate supported native SwiftMath typesetting while preserving
   structural editing, selection, Chinese IME, undo and editable source.
3. Diagnose native recognition from real OS errors and complete native 3D camera
   interaction consumers. A recognition backend error must remain visible.

Dependency decisions and their measured results belong in
`Docs/NativeMathLibraries.md`, `Docs/FormulaTechnology.md` and
`Docs/RecognitionVerification.md` when those changes are committed. Do not treat
an upstream capability claim as evidence that Axiom actually invokes it.

## Current blockers and remaining scope

- Run portable and native tests on the corrected source and fix actual failures.
- Finish, link and package native dependencies before switching numeric paths.
- Resolve OCR's actual native runtime failure and validate labeled printed and
  handwritten mathematical fixtures with correction and accuracy records.
- Audit every coverage row against its implementation and real evidence. Existing
  `partial`/`pending` values are retained until stronger evidence exists.
- Complete physical macOS 27 acceptance: IME/keyboard/trackpad, VoiceOver, document
  conflicts/autosave, offline operation, recognition, Shortcuts discovery, export
  rendering, frame pacing, memory and cancellation. CI launch cannot replace it.
- No `Docs/AcceptanceEvidence.json` with complete physical acceptance exists;
  `script/release_gate.py` therefore continues to block publishing.

## Resume commands and environment

```bash
git fetch origin main
git status --short --branch
git log -5 --format='%h %ad %s' --date=iso-strict
# Fast-forward only after preserving any unrelated local work.
python3 script/version.py
python3 script/check_repository.py
swift test --parallel --xunit-output artifacts/tests.xml
python3 script/test_interfaces.py
```

On an Apple Silicon Mac with macOS 27 / Xcode 27:

```bash
./script/build_and_run.sh
./script/make_distribution.sh
python3 script/release_gate.py
```

The continuation Linux workspace initially had no `swift` executable in PATH.
Do not describe local metadata checks as compiled Swift tests. Use the actual
CI runs or a verified installed toolchain and retain command output/evidence.

## Persistence rules for subsequent work

After each independently verifiable change, update this record and affected
coverage evidence, run meaningful checks, commit to this same repository, and
inspect its CI result. Keep failures and unimplemented requirements visible.
Record source commit/run identifiers rather than relying on chat history.
Increment only the canonical numeric build; keep this single full-scope Beta
target. Do not create a tag, Release or claimed completed installation artifact
while any full-scope or native/physical acceptance gate is unmet.
