# Mac Build 70 interface failure: immutable original readback

This is a read-only diagnostic record, not a product rerun or an acceptance result.

## Actual source and archive

The original native job is [52980778444 / 164039131648](https://github.com/airanluo-dot/Axiom/actions/runs/52980778444/job/164039131648).
Its workflow head is `bd797400dd33ce756c5b2dca201dcac3add3d883`; the actual reference-suite checkout is `cde98ecb453e29a3ab4c62e6c4ac1a24d56a7ce8`, Build 70, source fingerprint `d2394c47b9be60f3a181dcacb730bce389cb4b10e0c5db6b9e9f306353082656`.

Official early artifact `18338112555` is `Axiom-native-package-reports-cde98ecb453e29a3ab4c62e6c4ac1a24d56a7ce8`: **7,228,398 bytes**, SHA-256 `b1faf012a91fec9b8397719b53a7ab5a3a1287bfbd90a2c9ea7f9364561d7ad1`.
The [read-only reader 52987295709 / 164060839098](https://github.com/airanluo-dot/Axiom/actions/runs/52987295709/job/164060839098) verified the complete original ZIP length/digest, official run/head metadata, every selected original member and all 73 suite-log hashes. It ran no Swift, helper, application or mathematical test.

`Docs/Evidence/NativeInterfaces-cde98ec/SelectedOriginals.zip` is an explicitly **derived selection**, not the official whole artifact. Its original 80 members are unchanged; the additional two members are official metadata and the reader receipt. It is **85,570 bytes**, SHA-256 `cb0a6730cb4021f65d10f58a6a88f4c08fbda4c48348a5d34d32e5b9bc1d6930`.
The complete BEGIN/DATA/END frames and all selected member hashes were separately verified in V8. The original official ZIP was downloaded and verified in the reader but is not duplicated in this directory.

## Observed failure

The original `ReferenceSuiteResults.json` contains **73 distinct suites: 72 exit zero and one exits 1**:

- `script/test_rational_partial_fractions_reference.py`.
- Its entire original suite log reports `caseCount=20`, `cliPassed=0`, `mcpPassed=0`, `requestCounts={}` and `verificationIssues=["Incomplete CLI factor verification replies"]`.
- The log SHA-256 is `23347b186a3bc8dcc6205e210ab9cb76f1f5ea2e2bfb4390f3f40f8cbaeb62e7`.

These zero passing counters do not establish 20 mathematical assertion failures. The collector did not finish a protocol's verification.

## Precise diagnostic boundary

The full original early ZIP member list has no `rational-partial-fractions/ReferenceResults.json`. More significantly, source inspection finds an existing loss of diagnostic data:

1. At `script/test_polynomial_factor_reference.py:129-145`, `invoke()` captures the actual subprocess record. Line 133 throws when the reply count differs, before returning that record.
2. The partial-fractions checker reuses this factor-named helper for **integration, differentiating the returned primitive, and evaluating returned expressions**. The error text alone does not identify which phase failed.
3. At `script/test_rational_partial_fractions_reference.py:298-311`, transcript persistence occurs only after `protocol_check()` returns. Its exception handler records only the error string.
4. The lower subprocess helper did capture stdout, stderr, the exit status or timeout, but the local record was not returned through that error path.

The early artifact therefore cannot determine the failed batch, first request, helper exit status, stdout/stderr, timeout or native mathematical root cause. Even a later saved per-suite receipt may lack that discarded local record. No missing output is reconstructed; no claim is made that Build 69 shares the same cause.

The selected original suite receipt/log, reader provenance, archive inventory, and this source audit are preserved together. Build 72 remains a separate source-specific run. Its optimized receipts were not uploaded when this one reader checked availability; no product execution was repeated.

The original complete 358 requirements, final acceptance and native/physical release requirements remain unchanged.
