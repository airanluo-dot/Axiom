# Historical workspace compatibility

The original schema-1 example is retained byte-for-byte from `cf7055b9a7508e4525a9e67a3d2898412623a8be`, `Examples/PreCalculus.axiom`, Git blob `a725918150873df355af819fdec49de243fafa1d` (1864 bytes). This is a real earlier repository document. The first schema is 1; no historical schema 0 is invented.

The fixed 18 cases execute both real helpers. They cover reading the original without rewriting it, an explicit copy save with a new revision, cross-protocol JSON/Markdown roundtrips, future-version inputs whose shape no longer resembles schema 1, unsupported lower versions, invalid header types, and unknown fields under the supported version. Rejected file bytes and all original responses are retained. New future/invalid headers are diagnostic test inputs, not claimed released formats.

Current source `016a33a5b71317aa28164c41b10bc862611753a9` decodes the complete current model before checking the schema version. The baseline will determine whether changed future shapes receive a misleading missing-field/type error. No repair, execution success, native UI result or real cross-schema migration is claimed by this checkpoint.

Run the locked dependency checks, build both helpers, then `python3 script/test_document_compatibility_reference.py`. This does not replace full format, conflict, native, or physical acceptance. All original 358 requirement IDs and pending acceptance states remain.

## Actual original baseline

[Run 52952220961](https://github.com/airanluo-dot/Axiom/actions/runs/52952220961), source `c27ac2abd5624a391b06a76fbe9fcb4b0920bfcb`, Linux x86_64, source fingerprint `7e4c8ee93d6e2f367ef54618bb2298c45f72af74195eb0675f0d297ef783a58f`: 35 selected XCTest methods passed; CLI and MCP each passed 10/18 fixed cases. All four historical-document checks passed. Eight unsupported-version inputs per helper instead returned missing-data/current-format type errors. Rejected files stayed byte-identical. The real first failure is recorded in [the original receipt](Evidence/DocumentCompatibility-Before.json), [complete job output](Evidence/DocumentCompatibility-Before.log) and [source/artifact summary](Evidence/DocumentCompatibility-Before-Summary.json). No future-schema conversion has been attempted.

## Integration on top of Build 67

[Source and tests](Evidence/Cloud-DocumentHeaders67.json) preserve the
original header failures, the separate out-of-scope harness run and a first
17/18 correction. The final reader checks an integer header on the same
decoder before decoding the selected schema body. A future layout therefore
cannot become a misleading missing-current-field error. Lower unsupported
numbers have a separate message. A malformed header is distinct from an
unknown version. All 18 original cases now pass on both real helpers under
each of two temporary roots. The original Git blob and the bytes of every
rejected input were checked. Historical compatibility with the first recorded
schema is the demonstrated scope. Cross-version conversion is untested.
