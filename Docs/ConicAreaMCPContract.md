# Conic area MCP scalar contract restoration

## Original failure and immutable evidence

The Build 75 source `8b6f40954c2ed392ef7839be9ec05658e3d81823`,
fingerprint `634e0a2202a2fe318f267da4aa9f03e1806b17efc7c315fb2ae481cd81509893`,
ran the 38 area requests in Debug and Release. Each configuration passed 38 CLI
requests and 37 MCP requests. The only failure is `stored-document-measure`.

The original CLI result is the number 6.283185307179586. The original MCP
`structuredContent` is `{"result":6.283185307179586}` and its text contains
the same number. The mathematical value is independently checked as 2*pi.
The old checker issues were text/structured disagreement, measured-area
projection disagreement and CLI/MCP disagreement because the fixture omitted its
explicit scalar-return declaration.

The complete original responses are
[Debug](Evidence/PortableBuild75-8b6f409/ConicAreaDebugOriginal.json) and
[Release](Evidence/PortableBuild75-8b6f409/ConicAreaReleaseOriginal.json).
The official artifact is 18344216394, 4,264,399 bytes, SHA256
`039e86c3defe959a8fc8f2d71134b01cbfd452e9f7ff7043e5da8e8faa5531c8`.
The parent integrator verified its archive and member bytes. This branch reuses
those repository originals and verifies both original JSON hashes again.
[Before/Source.json](Evidence/ConicAreaMCPContract/Before/Source.json) binds the
original source, checker, fixture and both response members. The missing
declaration stays missing in the immutable Before fixture.

The archived reader's flattened failure metadata was incorrect. Only the actual
nested `results[].CLI/MCP` fields establish the one failed case; replay requires
that exact identity and the original three issue strings.

## Minimal correction

The branch advances without rewriting history from acaf8c9 to strict evidence
checkpoint `bc94dd2013424ae94f8200f064adf064f7ef2458`. Its product Sources,
Version and original 358 rows are unchanged. The only request fixture change is
restoring `numericScalar: true` on `stored-document-measure`, as already present
in the earlier verified 7e5d5de fixture.

GeometryOperationsRoute returns a JSON number for the explicit measure operation;
property returns a typed object. The shared MCP decoder permits the single-field
numeric wrapper only when the request fixture explicitly declares that contract.
It still verifies text agreement, numeric type and exact wrapper fields.
No response-driven guessing or broadly permissive decoding is added.

The 38 requests, mathematical expectations, exact/stored-coefficient distinctions,
0-ULP checks and all strict wrapper controls remain. Two reference self-checks
now read the actual fixture declaration and prove its removal still rejects the
wrapper. No product computation, source provenance or library behavior changes.

## Verification procedure

The dedicated Linux workflow first runs
`python3 script/replay_conic_area_mcp_contract.py`. It verifies immutable bytes
and runs both the original checker with the original missing declaration and the
repaired checker with the one-field correction over every original Debug/Release
response. It requires the old 38/37 outcomes and exact issues to persist while
the corrected contract accepts all 38 per interface. These are data replays,
not new product processes.

Next it runs the current independent reference self-checks, verifies the locked
native dependencies and SwiftMath, builds actual current Debug CLI/MCP helpers,
and runs `python3 script/test_conic_area_reference.py` with all 38 unchanged
mathematical requests. Original receipts and source fingerprints are retained
separately for the replay and fresh product execution.

No extra Mac job, full repeated reference batch, Version/Coverage change or
publication is included. Actual results for source
`9b4b14db4c01f5a5df641aa35b8a1a812b25f432` are recorded below.
The full target and physical acceptance remain pending.

Commands:

```sh
python3 script/replay_conic_area_mcp_contract.py
python3 script/test_conic_area_reference.py --self-test
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
swift build --product axiom
swift build --product axiom-mcp
python3 script/test_conic_area_reference.py --output artifacts/conic-area-mcp-contract/ReferenceResults.json
```

## Actual verification result

[Focused Linux run 53001396428](https://github.com/airanluo-dot/Axiom/actions/runs/53001396428)
and job 164108247411 completed successfully on the exact source above. The
checkout used Swift 6.2.4 in the Swift 6.2 Noble container on x86_64 Linux.

| Verification | Actual result |
| --- | --- |
| Replay original Build 75 Debug responses with original fixture | CLI 38/38; MCP 37/38, only stored-document-measure fails |
| Replay original Build 75 Release responses with original fixture | CLI 38/38; MCP 37/38, same original three issues |
| Replay those same original responses with restored declaration | Both configurations: CLI 38/38; MCP 38/38 |
| Remove the scalar declaration again | Wrapper remains rejected in both replay configurations |
| Independent reference and strict-wrapper self-checks | 44/44 |
| Newly built current Debug helpers | CLI 38/38; MCP 38/38; verificationIssues empty |

The actual locked native-dependency cache hit was
`native-math-Linux-X64-a3f795c3e91860583b3e050e517304f001ba7742c7d2b080f912d502bf4ce495`.
Both `build_native_math.py --check` and `verify_swiftmath.py` passed before the
actual helper builds and requests. No new XCTest or Release build was requested;
the Release evidence above is explicitly an offline replay of the original
Build 75 Release replies.

The [source scope](Evidence/ConicAreaMCPContract/After/SourceScope.json)
checks the exact source and Tests tree identities against bc94, preserves
Version/Coverage/strict gates and verify.yml, and confirms that the mathematical
check function and shared MCP decoder are unchanged. The only fixture change
is the declared scalar field; all 38 requests and mathematical expectations
remain identical.

[Summary.json](Evidence/ConicAreaMCPContract/After/Summary.json) links the
[full original job log](Evidence/ConicAreaMCPContract/After/Job.log), every original
receipt, their byte counts and SHA256 values.
The fresh [ReferenceResults.json](Evidence/ConicAreaMCPContract/After/ReferenceResults.json)
has SHA256 `4e7f11fd42e7f9c40a17c4c8fe6e34c50086a28c30cfb71b18fda41d623c216a`;
the [ReplayResults.json](Evidence/ConicAreaMCPContract/After/ReplayResults.json)
has SHA256 `f1f26d8c0ebc16f6c2c5ef0f8b9bff4be282b231a05b11eefff23e9e5c916191`.
All nine emitted originals were recovered only after complete BEGIN/DATA/END
frame, byte-count and SHA256 validation. Artifact 18343604928 is also identified
by the API-reported archive digest in the summary; the complete archive was
not separately downloaded for this repair.

The full workflow source fingerprint was
`c8b3136c280f7302ae88247e3cf87c2d53d41c15b4017f2bcb48fe779eebeeda`.
The fresh helpers returned the existing display version 0.1.0 Beta 1, Build 76.
No version was changed by this repair. Native macOS execution, the current
full native batch, the 358 final requirement acceptances and physical acceptance
remain separate and are not inferred from these Linux results.
