# Finder reference URLs and read-only routing diagnostics

This checkpoint retains the full original Finder UI case and all 358 final
acceptance requirements. It does not establish a successful Finder open.
No file association, document, or pasteboard is written by this change.

## Original failures

The immutable originals are in
[NativeUIFailures-69-70](Evidence/NativeUIFailures-69-70/RootReadback.json).
Build 69 run [52976879480](https://github.com/airanluo-dot/Axiom/actions/runs/52976879480)
and Build 70 run [52980778444](https://github.com/airanluo-dot/Axiom/actions/runs/52980778444)
both selected the correct UI-saved file and issued the same real Finder
double-click. The configured application did not satisfy the original
30-second foreground wait. The original file identity, bytes, two block IDs,
and Finder selection were retained. Neither original contained a post-click
foreground process or LaunchServices handler identity; the cause is still
unresolved.

For Build 70, the actual Copy URI was
`file:///.file/id=6571367.2445408`. Foundation resolved it to the original
`StudentWorkflow.axiom` path. Both observations retained device `16777228`,
inode `2445408`, 1,020 bytes and SHA256
`9029ac43628971b5b0bfd5c69a161139229c87d8984980be1e5fb9dc89304653`.
The opaque reference's first component is not interpreted as the POSIX device.

The existing Python validator additionally required the original Copy string
to equal the path URL. That would reject this legitimate native reference even
after a successful UI flow. It did not cause either original foreground failure:
the failed-receipt check executes first, and the Swift UI case had already
accepted the actual file binding. The original failed receipts remain failed.

## Narrow changes

The Finder test reuses the read-only diagnostic addition from
`63ea8c1846d6166ca7ee1ff7f36235a33936563f`; no other source or policy from that
parallel branch is selected. The default-handler/category/count fields remain.
It additionally records actual default and available application bundle URLs,
build versions, matching installed Axiom bundles, running Axiom PIDs and the
frontmost process. Snapshots surround the unchanged double-click and original
30-second wait. On a failed wait, a screenshot and AX description may be retained
only for the same previously verified Finder window, while Finder is still
frontmost. These optional diagnostics are not substitutes for the original
required captures, action order, reopening, source, intersection, or byte checks.

Original Copy bytes, SHA256, `standardizedFileURL`, and complete file snapshot
remain unchanged. Public Core Foundation APIs separately observe:

1. The original copied URI and whether it is a native file reference.
2. Its actual reachable file-path URL and a second complete file snapshot.
3. For reference form only, the reference obtained from that resolved path.
   It must equal the original copied reference exactly.

The Python validator accepts a reference only when the native method identities,
reference flag, exact round trip, standardized and resolved paths, device,
inode, document ID, revision, byte count and SHA256 all agree. It never resolves a
reference by parsing an inode or inventing a path. Original exact-path receipts
remain compatible. Historical failed reference receipts receive no invented
native resolution fields and cannot become passes.

References are saved only as original same-run diagnostic bytes. They are not
reused as durable file locators across restarts or volume remounts.

## Validation commands and current boundary

The isolated branch is `codex/native-finder-launch-20261231`, based on strict
`2806df84f4e310ca1812f36e0b350550067ad2f0`. Sources, Package, Version, public
Coverage, full verify and release policy are unchanged.

```sh
python3 -m py_compile script/test_native_finder_ui.py script/verify_native_finder_evidence.py script/test_native_finder_evidence.py
python3 script/test_native_finder_ui.py --check-configuration
python3 script/test_native_finder_evidence.py --output artifacts/finder-evidence-controls/Results.json
python3 script/test_coverage_gate.py --output artifacts/finder-evidence-controls/CoverageGateResults.json
```

The original implementation commit is
`499e36de4355a079f710c8f3e81b35d8222a8c30`. Its actual isolated Ubuntu
[run 52994634571](https://github.com/airanluo-dot/Axiom/actions/runs/52994634571),
job `164085565751`, completed successfully. Python syntax checks and the
separate-target configuration check passed; **51/51 controls passed with zero
failures, errors or skips**, and all 16 existing scope/status regression checks
passed while the actual release remained blocked. The original 37 control
methods are unchanged; 14 new methods bring the total to 51.

The actual checkout is clean, with source fingerprint
`3c363a577a764bacb5fd7518f493e81312c28a036f0f1815e1927d6aeba3c06b` and unchanged
Sources tree `d4216f7ceb26dac6ed69b5547fb61afedd536bfe`.
[The complete decoded original job log and source-bound readback](Evidence/NativeFinderURL-499e36/Readback.json)
are retained. The JSON receipts alongside that log are explicitly parsed from
its printed output, not represented as downloaded artifact member bytes.
The official 7,446-byte artifact metadata is retained separately; its ZIP was
not downloaded or independently rehashed for this readback.
They cover the valid reference binding, original path compatibility, missing or
wrong native methods, wrong reference ID, resolved/standardized path, inode,
device, hash, revision, count, raw string/hash and malformed/nonlocal URLs. A
control reads the actual Build 70 failed receipt and verifies it stays failed.
Synthetic control records are not Finder or macOS results.

The new Swift code has not been compiled or run on macOS at this checkpoint; the Ubuntu control pass does not change that boundary.
After integration, run the existing native Finder command in the same source
and app build that produced the original student UI document:

```sh
python3 script/test_native_finder_ui.py --app dist/Axiom.app --student-output artifacts/native-student-ui --output artifacts/native-finder-ui
```

The original one real XCUITest, zero skips/failures, same-source student receipt
and helper hashes, real Finder Copy and double-click, reopening, graph and file
bindings remain mandatory. Physical Finder/trackpad/VoiceOver acceptance remains
pending. No extra Mac run is started by this checkpoint.

## Public native API basis

- [NSWorkspace.urlForApplication(toOpen:)](https://developer.apple.com/documentation/appkit/nsworkspace/urlforapplication(toopen:)-7qkzf)
  observes the system-selected application without changing its association.
- [CFURLCreateFilePathURL](https://developer.apple.com/documentation/corefoundation/cfurlcreatefilepathurl(_:_:_:).md)
  resolves a reference to its actual reachable path.
- [CFURLCreateFileReferenceURL](https://developer.apple.com/documentation/corefoundation/cfurlcreatefilereferenceurl(_:_:_:).md)
  derives a reference from the resolved file; failure remains a test failure.
- [CFURLGetString](https://developer.apple.com/documentation/corefoundation/cfurlgetstring(_:).md)
  retains the reference string before any Swift URL bridging.
  The two file-URL creation APIs return `Unmanaged<CFURL>`; successful results
  are consumed with `takeRetainedValue()`, as required by their public signatures.
