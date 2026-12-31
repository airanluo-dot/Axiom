# Shared document file organization

Original requirement: AGENT-012. Work continues the one complete Beta target;
this is not a release stage and does not claim native acceptance.

## Baseline and isolated ownership

Branch: `codex/file-management-20261231`.
Integration base: `03c7a159de467f8f2507a90a8b2d599e0831c582`, whose parents preserve
latest cloud at branch creation (`5d914fbe18fcaa5556ed4565bc25a97f944eaeab`) and verified
file listing (`c6fd58a327e299a05bc748118c9c8f43433a98f6`). No existing cloud history is
replaced. The first checkpoint adds only a fixed executable fixture, its checker,
a focused Linux workflow and this record; product Sources are unchanged.
Actual baseline results are pending.

## Shared operation contract

| Operation | Required arguments | Behavior |
| --- | --- | --- |
| `document.move` | `path`, `destination`, `expectedRevision` | Move or rename the original file without overwriting an existing destination. Preserve original bytes, internal ID and revision. |
| `document.copy` | `path`, `destination` | Copy original bytes to another path; optional `expectedRevision` checks the source. This is a raw file copy, not a new document identity. |
| `document.trash` | `path`, `expectedRevision` | On macOS, use the real Foundation Trash service and return its actual resulting path. Other platforms report unsupported and retain the file. Never permanently delete. |
| `directory.create` | `path` | Create one empty directory under an existing parent; refuse an existing file or directory. |
| `directory.list` | `path` | Return sorted typed entries. `recursive` defaults to false; `maximumItems` defaults to 10,000 and is bounded to 1...100,000. Exceeding the limit reports an error, not a truncated success. |

Both source and destination go through the existing configured workspace root
resolver. No new access policy is introduced. Moves/copies require an existing
destination parent; callers can create it explicitly. Hidden entries stay skipped
and directory symlinks are not traversed. Entry kinds are `file`, `directory`,
`symbolicLink` and `other`, so a `.axiom` directory never becomes a document file.
File metadata errors remain errors. Listing checks cancellation while traversing.

Successful copy/move results contain `source`, destination `path` and the unchanged
`document`. Trash additionally reports `trashed: true` and only the actual system
path (or null if the system does not provide it). Directory creation returns
`path` and `created: true`; directory lists return `path`, `recursive` and
`entries` of `path`, `name` and `kind`.

On macOS, Foundation coordination uses the URLs actually passed to its accessor.
Moves notify presenters before and after the move. The Trash destination must be
taken from the system output, never constructed. Relevant primary documentation:
[coordinated writes](https://developer.apple.com/documentation/foundation/nsfilecoordinator/coordinate(writingitemat:options:writingitemat:options:error:byaccessor:)),
[willMoveTo](https://developer.apple.com/documentation/foundation/nsfilecoordinator/item(at:willmoveto:)),
[didMoveTo](https://developer.apple.com/documentation/foundation/nsfilecoordinator/item(at:didmoveto:))
and [Trash](https://developer.apple.com/documentation/foundation/filemanager/trashitem(at:resultingitemurl:)).
These are implementation contracts; documentation lookup is not runtime evidence.

## Fixed actual checks

`Tests/Fixtures/document-file-reference.json` fixes **36 requests per actual
executable**. The checker creates original, protected and Trash-control documents
through the real API, then independently changes only the original JSON whitespace
to verify byte-preserving copy/move. It tests rename, relocation, both copy modes,
revision conflicts, destination collisions, path boundaries, typed shallow and
recursive listings, hidden/link behavior and resource/type errors. It reopens real
results. On Linux, Trash checks only explicit unsupported errors and unchanged
bytes. On macOS, it must inspect the real returned Trash path and restores only
that synthetic fixture for cleanup. No user files are used.

```sh
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
swift test --parallel --filter 'AxiomDocumentTests\.(DocumentListingTests|DocumentTests|DocumentFileOperationsTests)/|AxiomAutomationTests\.(AutomationTests|FileOperationsTests)/' --xunit-output artifacts/file-management/tests.xml
swift build --product axiom
swift build --product axiom-mcp
python3 script/test_document_file_reference.py
python3 script/test_document_list_reference.py --output artifacts/file-management/DocumentListReferenceResults.json
```

Default new receipt: `artifacts/file-management/ReferenceResults.json`.
The previous 21 shared controls and unchanged 14-request listing fixture run
independently of new-operation failures. Raw process input/output and file
inventories are retained. Original failed inputs and expectations must remain
unchanged when product methods are added.

The root integration owns version/coverage, reference-suite registration and the
single native validation batch. Existing system Rename, Duplicate and Move To
menus are not reimplemented. Actual App Intents, file presenters, native menus,
Trash, Finder and the complete original requirement remain pending runtime and
acceptance evidence.
