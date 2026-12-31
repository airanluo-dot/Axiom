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
