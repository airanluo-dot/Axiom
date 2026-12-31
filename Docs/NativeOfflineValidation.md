# Executed offline verification

## Scope and integration

Base source: `8f1bf0e810a7b8a49cba20dcc3123cb4a40ad3c5`.
Implementation branch: `codex/native-offline-20261231`.
Target remains Axiom 0.1.0 Beta 1, Build 65 until the next combined build.

`script/run_native_offline.py` is development verification tooling. It does
not ship inside the application or create a Python runtime dependency for the
product. It runs an existing native check under the host's
`/usr/bin/sandbox-exec` network-denial policy. The original relocation and
formula-recognition scripts retain every input, expected value, byte check, and
failure condition.

The runner first starts an ephemeral IPv4 listener on the authorized CI Mac's
loopback interface. An unconfined child must exchange an original nonce with
that listener. The same child, using the exact subsequent denial policy, must
fail the socket operation with EPERM or EACCES. Connection refusal, timeout,
malformed JSON, failed launcher, and exit-by-signal do not prove isolation.
The listener must receive exactly the one unconfined request.

Only after that calibration does the existing verification command run under:

```scheme
(version 1)
(allow default)
(deny network*)
```

The verification process and its directly inherited children receive that
restriction. The runner retains its exact policy, actual OS/architecture,
calibration commands and responses, source commit/fingerprint, verification
exit status, and original stdout/stderr bytes with SHA256. A nonzero exit stays
a failed check. There is no unconfined retry that could be mistaken for an
offline pass. No files, signatures, helper binaries, or entitlements are rewritten.

This adds runtime evidence for the exact exercised packaged CLI/MCP operations.
It does not certify every operating-system service, disconnect the physical
Mac's network, establish the native UI's complete offline behavior, or prove
the entire 358-row acceptance scope.

## Commands

After preparing the actual dependencies, model, and ARM64 application:

```sh
python3 script/run_native_offline.py --output artifacts/native-offline/relocation/Results.json -- python3 script/test_native_bundle.py dist/Axiom.app --output artifacts/native-bundle/RelocationResults.json
python3 script/run_native_offline.py --output artifacts/native-offline/recognition/Results.json -- python3 script/test_formula_recognition_bundle.py dist/Axiom.app --output artifacts/formula-recognition-bundle/Results.json
```

The existing two independent workflow steps use these commands, rather than
duplicating the same full suites again. Their original evidence paths remain
unchanged. A failure of either step does not suppress other independent native
diagnostics.

The existing host must supply the isolation runner, and the live permission
control must succeed. Its absence or inability to enforce the restriction is a
failed verification, not a successful skip. The tool is confined to development
verification; the application has no dependency on it.

## Portable controls and remaining acceptance

`python3 script/test_native_offline.py` executes seven proof-control methods,
including an actual local TCP exchange. The negative cases guard against
reporting unrelated launch failures or closed ports as successful isolation.
Those portable controls do not run macOS, the packaged helpers, or formula
recognition and cannot establish native offline acceptance.

At this implementation commit, no new native pass is claimed. NATIVE-003 remains
pending final acceptance. The next combined Apple Silicon CI must execute both
network-denied commands and preserve their actual receipts.

## Platform references

- [Apple: sandbox capabilities inherited by directly launched helpers](https://developer.apple.com/documentation/security/discovering-and-diagnosing-app-sandbox-violations)
- [Apple Developer Technical Support: sandbox inheritance and executable entitlements](https://developer.apple.com/forums/thread/747499)
- [Apple Developer Forums: sandbox-exec availability and deprecation discussion](https://developer.apple.com/forums/thread/661939)

The development harness checks actual availability and behavior on the current
runner; these references are not treated as proof that this particular Mac run
executed successfully.

## Recorded portable execution

[Run 52931019167](https://github.com/airanluo-dot/Axiom/actions/runs/52931019167),
source `3e9d3fa4b1d1d4956c9ef4dda7f7dae1a04b63cd`, passed all seven
controls in 0.216 seconds. The original 358-row repository metadata check passed.
[Receipt](Evidence/NativeOfflineControls-3e9d3fa.json) and
[full original job log](Evidence/NativeOfflineControls-3e9d3fa.log) preserve the
actual result. This was Ubuntu, not a Mac isolation or product check.

## Combined workflow

The combined PR workflow keeps the ordinary host checks and repeats them in
two independent calibrated runs. Each isolated command has its own
`artifacts/native-offline/<kind>/NetworkPolicy.json`, stdout, stderr and
product results. A failed calibration leaves the overall workflow failed.
Ordinary helper checks, the separate pen diagnostic and native student tests
remain eligible even if network denial cannot be calibrated. The release
workflow also requires both isolated commands. A successful loopback control
on Linux provides no Apple isolation or physical offline-use guarantee.
