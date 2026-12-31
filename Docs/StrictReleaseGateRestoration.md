# Restore the complete first-Beta release gate

> 历史记录。并行分支当时沿用了先前的发布条件。项目所有者更新后的
> [Beta 1 试用要求](ContinuationAuthority-2026-12-31.md)适用于当前版本。
> 保留原始测试、失败和修复，验收状态不因发布而改变。

## Observed source and authorization boundary

This isolated repair starts at main `a500c36399d3317f949e3eb70e35623646c2ba52`.
The current user requires genuine final acceptance for every original requirement,
native tests and physical Mac use before any tag, installer release or publication.
The first Beta has no exemption. Parallel repository statements do not replace
that instruction.

The original main source's `release_policy` returned `beta-trial` for
`v0.1.0-beta.1`, and `check_scope` returned before reading coverage or physical
evidence. Nine workflow conditions also skipped full checks. That source's
Coverage still contains 358 partial/pending rows, and its tree has no
`Docs/AcceptanceEvidence.json`. The baseline source and historical test records
remain in Git; none is relabeled as accepted.

## Minimal repair

The compatibility `--policy` interface remains and returns only
`full-acceptance` after canonical-version validation. Scope validation is
unconditional: original requirement identity, complete implementation, actual
acceptance records, all eight native/physical evidence categories, current
source fingerprint/build and attachment digests remain required.
The workflow keeps main/source checks, locked caches, real installers and
packaged helper/offline checks plus failure evidence. All nine conditional
test exemptions are removed. It still publishes only after the final gate.

The original 16 strict metadata controls from
`b06792611ccaa9913ed26e3c6d0492dbb51c7392` are retained. Three additional
first-Beta controls check the full policy, rejection of an incomplete original
requirement and rejection of a missing native/physical acceptance record even
when synthetic metadata is complete. Those fixtures exist only in memory;
no actual coverage row or acceptance file is written.

Current contract/readme/release-note text is corrected. The notes return to
UNRELEASED pending actual acceptance; implementation examples and observed
limits remain. Existing development history is retained under an explicit
correction of its unsupported policy statements.

## Verification

The dedicated workflow performs Python-only controls, source/Version identity,
the actual release-gate refusal, version-history compatibility and original-byte
capture. It has contents:read, an isolated branch trigger and no Mac or publication
step. The actual first and final results are preserved below without rewriting
their tested code or original failures. The full product and physical acceptance remain
pending regardless of these policy controls.

The main integrator owns the complete candidate. This branch does not push main,
alter version metadata, create releases/tags, or change the original 358 rows.

## First actual Python execution

[Run 52998617690](https://github.com/airanluo-dot/Axiom/actions/runs/52998617690)
executed source `6df25287de92990caa8be36f17caadbc2e27dada` on Ubuntu with
Python 3.12.3. The original a500 gate functions really returned beta-trial despite
358 incomplete requirements; this safe observation never called publication.

The repaired actual gate returned exit 1 for incomplete scope. All 19 scope
controls passed in normal Python and again with -O. All 16 version-history and
9 installed-guide controls passed. The overall job failed because two of the 19
existing distribution tests still asserted that the first Beta should publish
without acceptance. They raised errors when missing Coverage was correctly
rejected; the other 17 methods passed.

The original job log, all JSON/log bytes and both obsolete policy source files
are retained in [FirstAfter/Summary.json](Evidence/StrictReleaseGate/FirstAfter/Summary.json).
The next checker revision keeps the original first-Beta, future-version and
inert installer inputs, but requires full-acceptance and refusal before installer
or history publication checks. It also requires no passing release receipt to be
written. The other 17 distribution methods are byte-for-byte unchanged.
This changes an explicitly revoked policy expectation, not a mathematical
reference, tolerance or required acceptance threshold.

The second actual Python result is preserved below. Main restoration, cancel
operations and any full native run are owned by the main integrator.

## Final actual Python execution

[Run 52999125888](https://github.com/airanluo-dot/Axiom/actions/runs/52999125888),
job `164100601865`, completed successfully on source
`ef9530966b914d84278041de03ad146cc566e0f4`. Its actual fingerprint is
`83ac7624d8d728c81d677d79ba4e4fd327fe24e8f6d4737e0250739b5c576b74`.
All 19 scope controls passed in normal Python and with assertions disabled;
the original 16 identities remain. All 19 distribution controls, 16 version-history
controls and 9 installed-guide controls passed. The six canonical version CLI
fields and `--fingerprint`/ `--policy` interfaces matched actual source metadata.

The real release gate returned **exit 1** with the 358 incomplete IDs. This refusal
is the expected security/acceptance behavior; the successful test job does not mean
the product gate passed. No acceptance file, published tag/release, distributable
installer or Mac execution was created by this workflow.

The complete final original log is 124,023 bytes, SHA256
`40ab478ade7481202a6712b9cf861f03502f8537a29abb138aac17d43561b7a7`.
[After/Summary.json](Evidence/StrictReleaseGate/After/Summary.json) records each
original member's size/hash, full normal/optimized control receipts, actual CLI
output and API artifact metadata. Original members were restored from complete
numbered base64 frames and checked against their byte counts and SHA256.
Artifact `18343773085` has API-reported size 16,767 bytes and digest
`e08d4acb7176b2346e2ba975bbb7f1aa80c012ec3809caa586d2e28c52c6ff19`;
this is not a claim of an additional ZIP download.

[After/SourceScope.json](Evidence/StrictReleaseGate/After/SourceScope.json)
records unchanged product Sources/Version/Coverage inputs, all 19 scope IDs,
the two corrected distribution-policy methods, the unchanged other 17 methods,
and preserved publication-workflow checks. A second agent's read-only review of
the gate and workflow found no concrete blocker; it is not counted as execution.

## Integration into the newer strict main

Apply the policy/checker/doc changes to the main integrator's newer source.
Do not replace its product tree, version, Coverage records or entire continuation
history with this branch's immutable a500 baseline. Retain all real native and
mathematical progress. Prepend this policy correction to the current continuation.
The current original 358-item and physical acceptance still govern the same Beta 1.
