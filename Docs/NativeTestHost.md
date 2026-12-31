# Native framework identity and the Swift Testing host

## Build 56 failure evidence

Source commit: `cb6aa41dd78ba3aa6b6e76cfe67863780896952b`.
The [focused native run](https://github.com/airanluo-dot/Axiom/actions/runs/52890728131)
and [job 163741803048](https://github.com/airanluo-dot/Axiom/actions/runs/52890728131/job/163741803048)
actually failed on Apple Silicon, macOS 27, Xcode 27.1.
Both the original recognition suite and its subsequent isolated raster test
terminated with signal 5. The crash collector retained two original reports.

The unchanged [focused artifact](https://github.com/airanluo-dot/Axiom/actions/runs/52890728131/artifacts/18299970817)
is preserved as `Docs/Evidence/HandwritingNativeTrap-Build56-Focused.zip`,
70,490 bytes, SHA256
`a1aa34a7333e2cb7a3d7f4a6fd4876a86c8d9b146fea940cecd1c47fd62c74c9`.
It contains the original logs and reports, not reconstructed stack traces.

| Original report | Bytes | SHA256 |
| --- | ---: | --- |
| `0-swiftpm-testing-helper-2026-12-31-031210.ips` | 46,465 | `abb56628715b57b31a5be4e7364f123978a022e6659e9047fdeb058967f5a05c` |
| `0-swiftpm-testing-helper-2026-12-31-031224.ips` | 29,329 | `2a996f737f921a412556a9013a9985bbcdee1c1e8eacc5afa13f7337461dd87a` |

Both reports record `EXC_BREAKPOINT`/`SIGTRAP` and CoreFoundation's diagnostic
`CFEqual() called with NULL first argument`. The relevant stack is
`_CFPrefsGetCacheStringForBundleID` ← `_CFPreferencesSetValueWithContainer` ←
`-[PKReplicaManager _saveStateImmediately]` on `com.apple.PencilKit.replicas`.
In the isolated process, it continues through `PKDrawing.init(strokes:)` to
`makeNativeStrokeDrawing` (`NativeStrokeDrawing.swift:14` in that source).
All three `PKStroke` constructions completed, but `drawing.native` did not.
This process never reached PNG rasterization or model inference. The other
report shows the same framework preference failure during an asynchronous
replica save; its last recorded drawing stage was `drawing.render`.

These stacks establish a native preferences-domain failure. They do not by
themselves establish the runtime main-bundle identifier or explain the separate
PencilKit nil-text/fraction-candidate result. The packaged CLI/MCP processes
retain their own independent evidence below.

The complete [Build 56 native job](https://github.com/airanluo-dot/Axiom/actions/runs/52890728145/job/163741802475)
subsequently finished. Its [artifact 18299812084](https://github.com/airanluo-dot/Axiom/actions/runs/52890728145/artifacts/18299812084)
has SHA256 `2aa52b8cccb2e637ca02298686906e1243cd9a635089d0d54325adcff403d67e`.
Both `stroke-text` and `stroke-formula` requests, independently through CLI and
MCP, exited `-5`. All four LLDB reruns recorded a stopped backtrace. In each,
the failing chain is `makeNativeStrokeDrawing` → `PKDrawing.init(strokes:)` →
`PKReplicaManager` replica checkout/state save → `_CFPrefsGetCacheStringForBundleID`
→ `CFEqual.cold.2`. This independently confirms the same preferences-domain
failure for these four helper requests. It does not merge the separate nil
recognition result into this cause. No derived-image inference ran because the
independent raster process had not produced its PNG.

`Docs/Evidence/HandwritingNativeTrap-Build56-Helpers.zip` preserves the original
helper transcripts, LLDB output, JSON results and all eight collected reports
from that artifact. `PreservationManifest.json` lists each unchanged file's
SHA256 and source artifact. This selected-evidence ZIP is 170,441 bytes, SHA256
`49acded23de7b61c27f87eaec95bffdc31e897b198696de363c136ca01a45b0d`.
A debugger's zero exit is not a recognition pass.

## Build 57 host compilation blocker

For source `fd2805d2b010f13cc7d7849fccb18acd0f93b6fc`, the first native
attempts ended before a hosted runner acquired either job. The actual GitHub
annotations and completed/cancelled job metadata are preserved in
`Docs/Evidence/Build57-NativeQueueResults.json`; that scheduling result does not
establish any native test outcome.

The focused [attempt 2, job 163763021092](https://github.com/airanluo-dot/Axiom/actions/runs/52895040774/job/163763021092)
did run on ARM64, macOS 27 and Xcode 27.1. Both wrapper invocations failed while
compiling the development host, before any Swift test bundle was launched.
The original compiler receipts show the resolved Xcode Clang was called
without an SDK root and reported `CoreFoundation/CoreFoundation.h` missing,
with its framework search falling back to `/System/Library/Frameworks`.
`Docs/Evidence/Build57-FocusedAttempt2Results.json` indexes the unchanged
artifact and complete job log. No host identity, raster PNG or recognition
result was produced; the Build 56 PencilKit failures remain unverified.

The wrapper now obtains both Clang and the SDK from `xcrun --sdk macosx`,
records `--show-sdk-path` and `--show-sdk-version`, and passes that path as
`-isysroot` for the C host compilation and linking. It keeps the same ARM64
target, deployment minimum, embedded Info.plist, warning checks and test
arguments. This uses the documented [Clang system-root option](https://clang.llvm.org/docs/ClangCommandLineReference.html#cmdoption-clang-isysroot)
and the macOS SDK-selection mechanism described in the official
[CMake SDK documentation](https://cmake.org/cmake/help/latest/variable/CMAKE_OSX_SYSROOT.html).
No SDK files or installed tools are changed. Python syntax validation can run
locally; actual host linking and subsequent recognition still require a new
native CI run of the corrected source.

## Build 58 native validation and remaining nil candidate

The [complete native job 163767874247](https://github.com/airanluo-dot/Axiom/actions/runs/52898681523/job/163767874247)
finished for source `1d0745ae81c70933db1561661dfa92bdc8ed5745`.
`Docs/Evidence/Build58-NativeCIResults.json` indexes the original 207-member
artifact and complete job log with individual SHA256 values. The host receipts
record the actual selected `MacOSX27.0.sdk`, a compiled host identity of
`io.github.airanluo-dot.Axiom.native-test-host`, and nine real entry-point
receipts in each of the full and isolated invocations. Both recorded
`identifiedHostActuallyUsed=true`; their exits are respectively 1 and 0.

The original XCTest XML contains 967 passing tests. Swift Testing contains
109 tests, 108 passing and one failure: the original fraction-candidate
requirement at `NativeStrokeRecognitionTests.swift:52`. PencilKit version 9
again returns nil for the entire drawing and each of its three real stroke
subsets. The input, measured groups and nil results are retained. This remaining
text-recognition failure is distinct from the previous preferences trap and
the Build 57 host compiler failure.

The independent raster test passes. Both pixel-registration records find ink
at all 27 original source points, including eight positions not satisfied by
vertical reflection. The real 8,945-byte PNG has SHA256
`cd9fd60b087c08c0a7268d535fd992236914e668d6838d38ca3de5af634c878f`.
The existing offline CoreML formula backend reads this drawing as
`\frac { 2 } { 3 }` and retains its raw tokens and drawing-to-image provenance.

Relocated helpers report their actual `.cli` and `.mcp` bundle identifiers.
All six independent processes complete without a signal termination: two
PencilKit text requests still have no candidate, while two original-stroke
formula requests and two derived-image formula requests produce that same
real LaTeX. The bundle verifier passes 12 protocol checks over six original
image fixtures, 20 mathematical checks over four single-formula images,
two recognition checks over the one original handwriting drawing, four
mathematical checks for that drawing, and two bounded incomplete requests
without evaluation. All 20 independent reference scripts pass on this source.

These results validate the host identity and raster corrections on the
recorded native fixtures. They do not establish general handwriting/OCR,
physical UI acceptance, or the original nil-candidate assertion. No installer
or release was published from this failed overall native test run.

## Repair and explicit checks

Apple's documented [single-file tool Info.plist mechanism](https://developer.apple.com/library/archive/documentation/Security/Conceptual/CodeSigningGuide/Procedures/Procedures.html#//apple_ref/doc/uid/TP40005929-CH4-SW6)
embeds a real property list in the Mach-O `__TEXT,__info_plist` section.
`script/version.py` now generates distinct CLI, MCP and development-test-host
identifiers and all their version fields from the existing `Version.json`.
`Package.swift` links the CLI/MCP dictionaries into their macOS executables.
Their normal shared version resource remains the same source of truth.

Recognition diagnostics now record the observed `Bundle.main.bundleIdentifier`
on every event and explicitly at `pencilkit.host`. A missing identifier is an
actionable `pencilkit.host-identity` error before drawing creation. The library
does not assign an identity to an unknown caller or mutate `Bundle.main`.

SwiftPM's installed `swiftpm-testing-helper` remains untouched. The independently
written development adapter `script/NativeTestHost.c` uses public
`CFBundleGetMainBundle`, `CFBundleGetIdentifier`, `dlopen`, and `dlsym` APIs.
It loads the **same built test bundle and exported C main entry point**, forwards
all original arguments and returns the entry point's exit status. It has its
own embedded identity, `io.github.airanluo-dot.Axiom.native-test-host`.
It is not a product dependency and is never copied into `Axiom.app`.

`script/native_swift_test.py` compiles that small host with the selected Xcode
Clang, checks its actual runtime identity, and selects it through SwiftPM's
public `--toolset` option. The original Swift compiler, framework paths, XCTest
runner, tests, filters, parallel option, xUnit output and nonzero exit codes
remain those requested by the caller. The wrapper preserves a fresh receipt
directory under `artifacts/native-test-host/`, including native source/binary/
plist hashes and each actual test-host execution. A zero SwiftPM exit without
an identified-host execution is reported as failure.

Run the same full native command through the wrapper:

```sh
python3 script/native_swift_test.py --parallel --xunit-output artifacts/native-tests.xml
```

Build 63 exposed a dependency in the former `--skip-build` command: a separate
App test target failed to compile, so package-wide test discovery could not load
its executable. The isolated raster invocation now builds and selects only
`AxiomRecognitionTests` and checks the actual completed Swift Testing case:

```sh
python3 script/native_swift_test.py --test-product AxiomRecognitionTests --filter nativeHandwritingRasterizationRetainsSourceCoordinateOrientation --xunit-output artifacts/recognition-check/raster-tests.xml
python3 script/check_native_raster_xunit.py artifacts/recognition-check/raster-tests-swift-testing.xml
```

The XML gate requires exactly the observed testcase
`AxiomRecognitionTests.nativeHandwritingRasterizationRetainsSourceCoordinateOrientation()`,
a finite nonnegative completion time, and no failure, error or skip. Empty peer
test suites are permitted. The original Build 58 XML is 1,137 bytes, SHA256
`6c6cd35ada9dacce365acb6dcbcbc7d9b997882d653bad0caa1585e29b20e42c`;
it contains one completed case and eight empty peer suites. A launched host or
an empty test selection alone cannot pass this check. Synthetic gate controls
and replaying that archived XML are not new native recognition evidence.

The option was checked against SwiftPM's fixed
[`SwiftTestCommand.swift`](https://github.com/swiftlang/swift-package-manager/blob/232c7e26344962870cb0d19ae8b7399f584c6c32/Sources/Commands/SwiftTestCommand.swift):
the selected test product controls both the build subset and the runner product.
The existing wrapper forwards it unchanged. Actual ARM64 execution of this
new isolated command remains pending until the corresponding CI source runs.

The focused command keeps its original test selection:

```sh
python3 script/native_swift_test.py --parallel --filter 'native(Formula|ImageRecognition|TwoDimensionalFixture|HandwrittenFraction|HandwritingRasterization)' --xunit-output artifacts/recognition-check/tests.xml
```

Every native release-workflow `swift test` invocation must use the same wrapper
with its original arguments. Portable Linux `swift test` is unchanged. Upload
`artifacts/native-test-host/` along with the original native logs and results.
No native result is established by Python syntax checks or Linux execution.

## Upstream contract, provenance and limits

The loader contract was checked against SwiftPM
[`Entrypoint.swift` at `232c7e26344962870cb0d19ae8b7399f584c6c32`](https://github.com/swiftlang/swift-package-manager/blob/232c7e26344962870cb0d19ae8b7399f584c6c32/Sources/swiftpm-testing-helper/Entrypoint.swift),
whose UTF-8 source SHA256 is
`457c415f96bc4dad0af9d0c0c125441f9808d1f0390504e5d77b28db5233d734`.
The upstream source is Apache License 2.0 with Runtime Library Exception;
no upstream implementation is vendored or linked by this adapter.
Swift Testing's [Darwin command-line documentation](https://github.com/swiftlang/swift-testing/blob/main/Documentation/CommandlineDebugging.md)
describes the bundle/helper invocation, and [SE-0387](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0387-cross-compilation-destinations.md)
documents toolset configuration and merging. The current SwiftPM
`UserToolchain.getSwiftTestingHelper()` locates the helper using toolset root
paths; the actual execution receipts verify whether the selected SDK did so.

At the local commit checkpoint, only Python syntax, generated plist consistency
and the non-native rejection path can be checked on Linux. ARM64 linking,
actual toolset selection, removal of the reported trap, source-to-PNG pixel
registration, original handwriting recognition, packaged helper behavior and
native UI acceptance still require the corresponding new Mac CI and real use.
Do not count this host correction as a passed OCR or complete-product result.
