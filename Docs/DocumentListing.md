# Document listing file types

Original requirement: AGENT-012 (file-management). This bounded change does not
complete file organization or native App Intents acceptance.

## Reproducible baseline

Base commit: `c49e3e10305a6f07063ef75579e7ea7fa8917815` on `codex/cloud-computation-20261231`.
Isolated branch: `codex/document-list-types-20261231`.
The first checkpoint adds only regression tests, a fixed interface fixture, its
verifier and a focused Linux workflow. It keeps the product Sources tree intact.
The first actual run is preserved below. Its product Sources tree matches the base.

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

## First actual run and checker correction

[Run 52945585938](https://github.com/airanluo-dot/Axiom/actions/runs/52945585938),
source `d3363e641673b2ecdb38bfa0796e3ae7c7aa7bba`, used Linux x86_64
and Swift 6.2.4. The native dependency check and SwiftMath verification passed.
The dependency-cache log explicitly reported no matching cache entry. The exact
Sources tree was `79884546be983172d3faba8e7c4c5875e01ee087`, identical to the base.

**19/21 XCTest cases passed.** The two actual failures are the recursive and
nonrecursive file-list regressions: both returned `empty.axiom`/`empty.AXIOM`
and `folder.axiom` directories. Existing positive file, extension, hidden, symlink,
read, revision and root-scope controls passed. **CLI passed 13/14**: its root list
included the same two directory paths.

**MCP passed 0/14 because the verifier omitted its required fixture root.**
`axiom-mcp` defaults to the current working directory, while the fixture was in
`/tmp`. All paths were correctly rejected by the existing workspace boundary.
This is a checker configuration error, not evidence that MCP reached the file-type
bug. The next checkpoint supplies `--root` with the dedicated fixture directory
to both helpers, without changing the fixed fourteen requests, expectations or
product Sources. The scoped baseline must run before the product correction.

The original [manifest](Evidence/DocumentListing-Before/Manifest.json),
[raw job log](Evidence/DocumentListing-Before/Job.log),
[XCTest XML](Evidence/DocumentListing-Before/tests.xml),
[source identity](Evidence/DocumentListing-Before/SourceIdentity.json) and
[full process/request/reply record](Evidence/DocumentListing-Before/ReferenceResults.json)
remain preserved. The artifact digest is GitHub metadata; it is not represented
as an independently downloaded archive checksum.

## Scoped executable baseline and minimal product change

[Run 52946927952](https://github.com/airanluo-dot/Axiom/actions/runs/52946927952),
source `71e4bc16851f4adc0520b136f69592eab887bd0a`, used the same product Sources
tree and fixed fixture. The actual native-cache log reports a matching cache hit.
The native dependency check and SwiftMath verification passed. **19/21 XCTest**
passed with the same two original failures. **CLI and MCP each passed 13/14**:
both root lists include the two directories; the other thirteen requests per
helper pass. The temporary roots are explicit and no path-boundary error remains.
See the complete [scoped manifest](Evidence/DocumentListing-ScopedBefore/Manifest.json),
[raw log](Evidence/DocumentListing-ScopedBefore/Job.log),
[XCTest XML](Evidence/DocumentListing-ScopedBefore/tests.xml) and
[actual interface record](Evidence/DocumentListing-ScopedBefore/ReferenceResults.json).

The product correction changes only the final filter in
`Sources/AxiomDocument/DocumentStore.swift`: a matching extension must also have
Foundation's regular-file type. File symlinks are resolved for this type check,
while the returned URL retains the original alias name. The directory enumeration,
recursive default, hidden-file handling, case-insensitive extension comparison,
path ordering, root resolver, document decoding and revision logic are unchanged.
File metadata errors propagate through the existing throwing API.

The corrected product has not yet been verified at this checkpoint. The same
21 shared tests and unchanged 14-operation-per-interface fixture must run on its
new source SHA before any success is recorded. Native macOS and App Intents
execution remain pending for the unified batch.

## Actual corrected result

[Run 52947630227](https://github.com/airanluo-dot/Axiom/actions/runs/52947630227)
completed successfully for product commit
`2e43129643ee288284a162ec18db9140fe910673`. The exact Sources tree is
`accb28f9583f708c4cb7d52384fca20f1a10e146`, and the source fingerprint is
`bdcca8db355b4dbda46a420581339fcd9b72cbd20592d4e630b94e273be1f5f6`.
Linux x86_64 / Swift 6.2.4 passed **21/21 XCTest**, **14/14 CLI requests** and
**14/14 MCP requests**. Both the fixture and verifier SHA-256 match the correctly
scoped failure baseline. The product change did not edit tests or expected values.

The native dependency check and SwiftMath verification passed. The actual cache
log reports a matching cache hit. Each interface's complete inventory before and
after list/open is identical, including file bytes and symlink destinations.
Real saved documents, uppercase extensions, nested children under `folder.axiom`,
explicit hidden-directory reads and file symlink aliases remain usable. Matching
extension directories are no longer returned as documents.

Permanent evidence: [manifest](Evidence/DocumentListing-Passed/Manifest.json),
[raw job log](Evidence/DocumentListing-Passed/Job.log),
[XCTest XML](Evidence/DocumentListing-Passed/tests.xml),
[source identity](Evidence/DocumentListing-Passed/SourceIdentity.json),
[all requests and replies](Evidence/DocumentListing-Passed/ReferenceResults.json),
and [run summary](Evidence/DocumentListing-Passed/RunSummary.json).
The evidence-only follow-up does not modify the product Sources tree and does not
trigger another focused build.

Register `python3 script/test_document_list_reference.py` in the unified reference
runner; its fixed operation count is 14 for each actual executable and its default
artifact is `artifacts/document-list/ReferenceResults.json`. The root integration
owns the shared runner and coverage record. AGENT-012 remains pending complete
acceptance; this result proves only the stated listing behavior on Linux.

## Remaining file organization scope

At base `c49e3e10305a6f07063ef75579e7ea7fa8917815`, source inspection confirmed that shared
`document.edit` action `rename` changes only the document title and `move` only
reorders document blocks. Existing create/save/import/export can write another
path, but no built-in shared operation moves or renames the original disk file,
performs an explicit raw file copy, creates an empty directory, lists typed
directory entries, or uses the macOS Trash. This is a source finding; unregistered
operations were not invented and described as tested failures.

The follow-on work is authorized on a fresh independent branch: shared
`document.move` (including same-directory rename), `document.copy`,
`document.trash`, `directory.create` and `directory.list`. It must preserve
revision and no-overwrite semantics, use Foundation coordination on macOS, and
never substitute Linux deletion for the real Trash. Native system File menu
commands remain owned by SwiftUI and must be exercised in the unified native
batch. No current Linux listing result establishes their acceptance.
