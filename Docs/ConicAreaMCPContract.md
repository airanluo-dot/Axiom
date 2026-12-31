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
publication is included. Actual replay and fresh-helper results are pending at
this source checkpoint. The full target and physical acceptance remain pending.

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
