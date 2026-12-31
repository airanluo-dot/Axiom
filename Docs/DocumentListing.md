# Document listing file types

Original requirement: AGENT-012 (file-management). This bounded change does not
complete file organization or native App Intents acceptance.

## Reproducible baseline

Base commit: `c49e3e10305a6f07063ef75579e7ea7fa8917815` on `codex/cloud-computation-20261231`.
Isolated branch: `codex/document-list-types-20261231`.
The first checkpoint adds only regression tests, a fixed interface fixture, its
verifier and a focused Linux workflow. It keeps the product Sources tree intact.
Actual results will be added after the run; no result is asserted here.

The original minimal request is `document.list` on a directory containing a
regular document saved by `document.create` and an empty directory named
`empty.axiom`. The fixed expected list includes the regular document and excludes
the directory. The extended unchanged fixture also includes a nonempty
`folder.axiom` whose real child document must still be found recursively.

The shared tests separately call `DocumentStore.list(in:recursive:)` with both
values of `recursive`. The public operation currently uses its recursive default;
this task does not change the operation schema. Existing hidden-file behavior,
case-insensitive extension matching, sorted paths, ordinary regular files under
active editing, file symlink aliases and the existing lack of directory-symlink
recursion have controls. The existing missing-directory and root-scope tests stay
in the focused run. Listing does not become document-content validation.

## Commands and evidence

```sh
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
swift test --parallel --filter 'AxiomDocumentTests\.(DocumentListingTests|DocumentTests)/|AxiomAutomationTests\.AutomationTests/' --xunit-output artifacts/document-list/tests.xml
swift build --product axiom
swift build --product axiom-mcp
python3 script/test_document_list_reference.py
```

The verifier sends **14 actual operation requests per executable**: seven creates,
three opens and four lists. It retains original request/reply/process transcripts,
file inventories before and after read-only calls, binary/resource hashes and the
source identity in `artifacts/document-list/ReferenceResults.json`. The fixture
is `Tests/Fixtures/document-list-reference.json`. Hidden documents are really saved
by the product and file symlinks point only to these temporary test documents.

The focused Linux run is not macOS, App Intents, Finder, native UI, signing or
complete 358-requirement acceptance. No version, coverage IDs or release tag is
changed by this work.
