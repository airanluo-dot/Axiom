> 历史分支记录。该分支的完整验收发布门槛已由项目所有者更新。
> Beta 1 采用[当前试用发布规则](ReleaseValidation.md)。本记录保留当时的证据和待办。

# Strict Build 72 integration checkpoint

This is a source checkpoint for the single Axiom 0.1.0 Beta 1 goal. It is not a release or a declaration of final acceptance.

## Source selection

| Module | Selected source and evidence | Actual verification already available |
| --- | --- | --- |
| Shared complex determinant / inverse | ffdd5d19e21d1b7154b3184a6d39bf45987725e6; fe34a1235084d2561246bd92a8b2df8abe010177 | Linux Swift 6.2.4, run 52978934475: 47 XCTest; each helper 32 original inverse + 7 unified + 27 determinant requests; 42 rational inverse, 10 Gaussian inverse and 20 Gaussian determinant ABI controls |
| Exact centered affine range | a8ab9458d3767d28b5675523c47a3b238ee83a05; 98351b6cde4361f8da907c69c885fd29f64d77dc | Linux Swift 6.2.4, run 52982254076: 163 XCTest; each helper 14 centered cases, original 14 conic, 152 planar, 24 arc requests and 14 arc roundtrips |
| Swift 6.2.0 optimizer repair | a77a6cb92fda44ef5cf4b080af5f65e0db201ff3; 0a4151a8387896fea1279708c107ee55a5f4217c | Run 52980438537: both Release helper builds, all original 61 XCTest and 32+7+6+19 requests per helper passed. Job failed in the independent evidence collector; original failed result retained |
| Native student/statistical/file evidence | a69bcfdc99dcaf49ec16880004b7a2e6daa4f4a3 | Run 52971447946: two original student methods, original statistics, 31 file XCTest and actual file/list helper operations passed on ARM64 VirtualMac2,1, macOS 27.0.1 / Xcode 27.1. This is not a physical Mac result |
| Previous full portable source | merge 6804f15a51350796324e3038c6eebcad0b6dd9a5 | Run 52976879480 attempt 1, actual job 164026211498: 1502 unique XCTest, 75 unique Swift Testing and 71 reference suites; no failures/errors/skips. Native attempt 1 cancelled before steps; only the native job was retried |

All figures above belong to their recorded commits and fingerprints. The combined Build 72 source has not executed full CI at this checkpoint. Existing actual before/after receipts and original failures remain immutable.

## Implementation decisions

The shared complex matrix entry uses the actual installed FLINT Gaussian fraction-free determinant/solve where its explicit budgets permit it, and the verified rational block inverse as a separately bounded fallback. Exact rank is distinct from the residual of the final rounded inverse. Signed-zero monomial/permutation handling preserves source orientation. No tolerance, reference fixture or platform requirement is relaxed. No old GaussianDeterminant implementation existed in strict 3aff; the integrated sources contain one GaussianMatrix translation unit and one separate rational ComplexMatrixInverse translation unit.

Centered affine calculations preserve the complete exact expression until the requested final projection. The public Double path retains zero signs only when each original term is individually zero; typed/exact offset paths do not use ignored translation fields as zero-sign metadata. The unchanged a8 source at ff4f4b10ce45bc81469f640b64260b26bb36672f actually ran the three additional zero controls: one failed because radius -0 became +0. This checkpoint selects the minimal original-radius branch at 1b4c8bb964d8ac38d3b1f2ed728c207a8dba7fdf, retaining the public Double provenance guard. Its actual complete focused run 52984693791 passed all 166 methods (zero failures/errors/skips), each helper's 14 centered requests and every original related conic/planar/arc reference. Final original evidence is preserved at 75738fcf83ba7189e8910e5e4c4716a6962ff778. The prior 163 result and this combined 166 result remain separately source-bound; neither is the strict integration's full result.

For ComponentPlanner, the selected guard-let source is the one actually exercised on the pinned original Swift 6.2.0 compiler. The equivalent external guard-case source has separate evidence and is not substituted under the former result. The external collection-shape regression and precision/linear helper options are retained. The repaired collector was actually rechecked in Python-only run 52984164885: all 61 original XML identities and 18 original ZIP members matched, all 14 corrupted-input controls were rejected and all 64 original replies per helper were rechecked without running Swift or helpers. Final proof is d9e083c7a684dfb8d2c57ae211256860d6391cf7; the original a77 workflow remains failed. The specialized component-release reproduction workflow intentionally fixes its original source boundary and 61 method identities; the general complete workflow executes all current tests and the actual optimized helpers.

The explicit App-host scheme points LaunchAction at Axiom.app. Generated xctestrun, host/test architecture, executable identity and actual build settings remain required. A settings query failure is recorded and still fails the overall result; independently verified executable diagnostics may continue. Both earlier and added build-settings controls remain present.

## Complete new-source verification

The only version source is Sources/AxiomVersion/Resources/Version.json (build 72). The executing environment generates the other version fields with python3 script/version.py. No generated version file was hand-edited.

The full workflow keeps the original Linux and macOS checks. Linux uses the immutable image observed in the completed Build 69 run, Swift 6.2.4:
swift:6.2-noble@sha256:0c3cb5ee1d26d362bed002529027e9eda5389bd67319a2bb0734ede78be6e122.
The original compiler regression uses its separate pinned Swift 6.2.0 image and is not described as 6.2.4 verification.

The 73-entry reference registry retains every original 71 entry and adds:
- script/test_complex_matrix_inverse_unified_reference.py
- script/test_centered_affine_reference.py

The existing independent inverse ABI verifier runs on both platforms. Four separate optimized precision/linear/list/collection steps use .build/release and retain each actual helper hash. Native package, offline and mathematical receipts upload before long UI operations; independent Finder results and full xcresult bundles remain retained afterward. Each source's actual failures still fail its complete job.

Commands for an available authorized build environment:

```sh
python3 script/version.py
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
python3 script/test_coverage_gate.py
python3 script/test_centered_affine_reference.py --self-test
swift test --parallel --xunit-output artifacts/portable-tests.xml
python3 script/test_native_math.py
python3 script/test_complex_matrix_inverse_native.py
python3 script/run_reference_checks.py
swift build -c release --product axiom
swift build -c release --product axiom-mcp
python3 script/test_precision_reference.py --binary-dir .build/release --output artifacts/optimized/PrecisionResults.json
python3 script/test_linear_algebra_reference.py --binary-dir .build/release --output artifacts/optimized/LinearAlgebraResults.json
python3 script/test_list_control_reference.py --binary-dir .build/release --output artifacts/optimized/ListControlResults.json
python3 script/test_collection_control_shapes.py --binary-dir .build/release --output artifacts/optimized/CollectionResults.json
```

On an authorized Apple Silicon / macOS 27 / Xcode 27 environment, use the existing native-host and verified formula-model preparation in Docs/FormulaImageRecognition.md, then the complete native workflow:
```sh
./script/build_and_run.sh
./script/make_distribution.sh
python3 script/test_native_bundle.py dist/Axiom.app
python3 script/test_formula_recognition_bundle.py dist/Axiom.app
python3 script/test_native_student_ui.py --app dist/Axiom.app
python3 script/test_native_finder_ui.py --app dist/Axiom.app --student-output artifacts/native-student-ui --output artifacts/native-finder-ui
```
The workflow's exact flags, environment and evidence paths are authoritative; these command names do not assert that this source was executed.

## Remaining work and publication

The original 358 requirement IDs/descriptions are unchanged and all final acceptance states remain pending. Existing partial verification is not a completion percentage. Physical Mac, trackpad, VoiceOver, Liquid Glass experience, complete feature-level acceptance and the strict release gate remain outstanding. The zero-radius and collector readback evidence is now integrated. The next step is to freshly compare remote heads, update the existing PR without overwriting parallel work, and execute the combined source.

Strict AGENTS, ProductRequirements, Acceptance, Architecture, release/coverage validation, release workflow and authority records are retained. The external trial waiver and trial release notes are not adopted. No tag, GitHub Release or public installer was created.
