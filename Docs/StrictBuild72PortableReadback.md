# Strict Build 72 portable original readback

The actual portable job [164057117575](https://github.com/airanluo-dot/Axiom/actions/runs/52986161482/job/164057117575) succeeded on checkout `a9ec8d0e41e5ac36bc374acd9987d6a0e6af19bb`, source fingerprint `7992c024eb6a154b8064598b7e8d97acc8bcd1a4dfe020c513c6c65ab03fd63d`. Its tree is `147bbd47ccae710444bd6538d516884aa2913f73`, equal to PR head `fe7709d2ad4109e2a352e4ed43984d54a2a7686e`. The recorded worktree changes are empty.

## Original results

The exact original XML contains 1,531 unique XCTest and 75 unique Swift Testing identities, without failures, errors or skips. All 73 exact registered reference suites exited 0. Their original files, full job log and log-envelope lengths/digests were independently recovered in the preceding evidence checkpoint.

The actual Release CLI and MCP builds both succeeded. The four separate optimized original JSON files record:

| Original suite | CLI | MCP |
| --- | ---: | ---: |
| Precision | 95 / 95 | 95 / 95 |
| Linear algebra | 16 / 16 | 16 / 16 |
| Lazy list control | 32 / 32 | 32 / 32 |
| Changing collection shapes | 19 / 19 | 19 / 19 |

All four record the same original executable hashes:

- axiom: `6d68d7ac18dfae4dcdc0642a24fe0c954059989772427d26a86c62bf05c771ab`
- axiom-mcp: `f11ebf28d4d53f710e26da817ec261217a6a2f852238c921dd3205dd2b7ce1c7`

These hashes were computed by the original executing checkers. The readback checked their consistency and source association; it did not rebuild or rehash executable files.

The original strict coverage receipt contains 16 passing metadata checks and 358 incomplete final requirements. Its actual invocation of `python3 -B script/release_gate.py` exited 1 with the full-scope acceptance diagnostic. No trial exception is used.

## Preserved bytes and transport

The entire official archive is artifact `18339965642`, 3,874,499 bytes, SHA256 `f0a1eb304cbef2b0a9239994e13123f7b15a68fbe3b4b70dd391fec6bbe222af`. The actual read-only [reader run 52989956917](https://github.com/airanluo-dot/Axiom/actions/runs/52989956917) downloaded and checked those complete original bytes, then read the required original members.

`SelectedOriginals.zip` is a **selected subset**, 115730 bytes, SHA256 `680548f5880a03898fc713a0e967161ecc279f22f6971339dc33b4539d41ac42`. It retains the original XML, suite receipt, four optimized receipts, build logs, native evidence emitter receipt and strict coverage receipt, plus explicitly named reader metadata. It is not the complete official archive. Root independently recovered its five contiguous base64 chunks and checked byte length and SHA256.

`OptimizedReadback.json` lists the original file hashes, exact cases, source identity and reader provenance. `ReaderPlan.json` fixes the expected immutable artifact. `Reader-164069763556.log` preserves the original reader stdout.

## Limits

This is evidence transport and consistency verification only. The reader executed no Swift build, product helper, native test or physical interaction. The source run still had native work in progress at readback. These portable results do not establish native, UI, physical or complete Beta acceptance; all original 358 final requirements remain pending.
