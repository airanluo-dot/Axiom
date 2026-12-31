# Restore the complete first-Beta release gate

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
step. Actual results are pending at this source checkpoint and will be preserved
without changing the tested code. The full product and physical acceptance remain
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

The second actual Python result is pending at this checkpoint. Main restoration,
cancel operations and any full native run are owned by the main integrator.
