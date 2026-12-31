# Strict Build 76 integration

> 历史记录。这里保留独立分支的原始失败与验证。本次发布条件已由
> [项目所有者更新](ContinuationAuthority-2026-12-31.md)。

## Source and acceptance boundary

Continue main `8b6f40954c2ed392ef7839be9ec05658e3d81823` and its full history. The latest integration base is `17686b24054d3799d23a1d11daf8c0e919aa5bb0`. This is a saved development combination, not a release or a passing current-source acceptance report. The root executor remains unavailable; actual execution below belongs to the named authorized GitHub Actions. No physical Mac acceptance is claimed.

Only canonical Version.json carries Build 76. Actual CI generates Xcode/bundle fields with `python3 script/version.py`. Marketing version 0.1.0 and Beta 1 are unchanged.

| Module | Selected evidence commit | Actual tested source | Source-specific result |
| --- | --- | --- | --- |
| Complex rank/spaces | 686d383ebda154125afd70ac647bea0d0edb3d0b | 2db91f66e83f9e2dff4db6bac652095da089e939 | Linux 78 XCTest; CLI/MCP 48 each; original matrix and ABI controls retained |
| Ellipse/conic perimeter | b876914c86c660ca8de1d42cdf5841586f78210b | 93ffc8163b549b7149dc53ca7fd0c680e4d9605a | Linux 41 XCTest; CLI/MCP 34 each; 23 ABI and 29 independent controls |
| Student t intervals | fc8cf9b8e6a5e901f47ccad6e374c5a90974f927 | c6b647da7c874e363a241bd8b4f80d0afe310198 | 21 XCTest; CLI/MCP 78 intervals,104 inference,35 normal each; whole job failed before the separate ABI probe |
| Student t ABI continuation | same selected commit | e73f389758efa830a141d106a7c824bb465fc5a2 | Identical product source tree; 36 numeric,17 boundary/environment,36 concurrent ABI checks; no Swift/helper rerun |
| Area scalar contract | 66220f18f1644ca297049ac234727253954919c7 | 9b4b14db4c01f5a5df641aa35b8a1a812b25f432 | Actual Debug CLI/MCP 38 each; 44 controls; original Debug/Release failure and corrected-contract replay retained |

Root counted original XML identities and actual result rows, checked archive/member hashes and verified unchanged product bases before selection. Original records are in [SourceSelection.json](Evidence/StrictBuild76/SourceSelection.json) and [StudentAreaIntegration.json](Evidence/StrictBuild76/StudentAreaIntegration.json). These results do not validate the combined checkout.

## Mathematical and contract changes

The existing exact Gaussian RREF drives complex rank and canonical bases. Column space retains original typed values and pivot order; row/null space uses certified reductions and residual checks. Left null space follows the existing transpose contract. The original nonreal-rank refusal input now expects exact rank 1; its ID,input,zero-ULP limit and old bytes are preserved. Complex eigen work remains separate and unfinished.

Perimeter uses the pinned FLINT elliptic integral and exact axis invariants inside ball arithmetic. It avoids destructive subtraction for a tiny minor axis and projects only the final representable result. Invalid/unbounded conics and resource/range failures remain explicit. The exact common-coefficient GeometryDocument transform and signed-zero provenance are retained.

Student t intervals retain the complete affine endpoints and beta/tail bounds before final rounding. The original shared failure used the wrong ABI receipt filename; it is recorded as a failure, with no invented ABI execution. The later direct ABI run used the same product C++ source tree, verified actual loaded FLINT/MPFR images and retained MPFR flags, exponent range and precision. Fixed references cover selected degrees and endpoints, not every positive real degree. One original wrong expected error code is corrected to the existing domain_error contract; all mathematical inputs/expectations are unchanged and the original bytes remain.

Area changes only restore the existing numericScalar declaration for stored-document-measure and add strict checker controls. No arithmetic source or tolerance is modified. The original 38-case Build 75 failed receipts remain failures; replay under the corrected declaration and fresh Debug execution are distinct evidence. The perimeter branch's older 36-case area result is not a current 38-case result.

## Combined verification

All original 75 suites remain registered. Spaces,perimeter and Student intervals bring registration to 78; this is not a completion percentage. Linux and Darwin each execute the new perimeter and Student ABI checks. Actual optimized Linux helpers and relocated/offline native helpers execute the added independent references. All original parser,RREF,area,handwriting,UI and strict release controls remain.

The Student reference adds only top-level cliPassed/mcpPassed derived from actual detailed protocol counters for the existing bundled-suite receipt reader. All original status,raw results,mathematical checks and passed conditions remain unchanged. This integration reporting change awaits the actual combined run.

```sh
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
python3 script/version.py
python3 script/test_coverage_gate.py
python3 script/test_conic_perimeter_reference.py --self-test
python3 script/test_conic_perimeter_native.py
python3 script/test_student_interval_reference.py --check-reference
python3 script/test_student_interval_native.py
swift test --parallel
python3 script/run_reference_checks.py
python3 script/test_complex_matrix_spaces_reference.py --binary-dir .build/release
python3 script/test_conic_perimeter_reference.py --binary-dir .build/release
python3 script/test_student_interval_reference.py --binary-dir .build/release
```

These commands are wired for actual execution; they were not run by the unavailable root executor. Product runtime remains offline with the same pinned dependencies.

## Outstanding

The exact combined Build 76 has not run. At last read, main Build 75 portable job failed only the known area suite; native packaging succeeded and CLI/MCP interoperability was in progress. Its eventual native/Finder result must be read from original artifacts. Historical Build 72 native XCTest/Swift Testing/student methods passed while protocol and Finder steps failed; those source-specific records are retained.

All original 358 requirement IDs/text remain unchanged, all final acceptance states remain pending, and the strict release gate remains blocking. Current-source Darwin,relocated/offline helper,complete native UI,physical-device and full-feature acceptance remain necessary for the same Beta 1.
