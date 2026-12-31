# Historical workspace compatibility

The original schema-1 example is retained byte-for-byte from `cf7055b9a7508e4525a9e67a3d2898412623a8be`, `Examples/PreCalculus.axiom`, Git blob `a725918150873df355af819fdec49de243fafa1d` (1864 bytes). This is a real earlier repository document. The first schema is 1; no historical schema 0 is invented.

The fixed 18 cases execute both real helpers. They cover reading the original without rewriting it, an explicit copy save with a new revision, cross-protocol JSON/Markdown roundtrips, future-version inputs whose shape no longer resembles schema 1, unsupported lower versions, invalid header types, and unknown fields under the supported version. Rejected file bytes and all original responses are retained. New future/invalid headers are diagnostic test inputs, not claimed released formats.

Current source `016a33a5b71317aa28164c41b10bc862611753a9` decodes the complete current model before checking the schema version. The baseline will determine whether changed future shapes receive a misleading missing-field/type error. No repair, execution success, native UI result or real cross-schema migration is claimed by this checkpoint.

Run the locked dependency checks, build both helpers, then `python3 script/test_document_compatibility_reference.py`. This does not replace full format, conflict, native, or physical acceptance. All original 358 requirement IDs and pending acceptance states remain.
