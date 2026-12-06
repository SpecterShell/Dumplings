# NSIS replay capture

Run `Capture-Trace.ps1 -RunName <fresh-name>` from the checkout. It reads the local fixture cache and assembles an independent NSIS stage inside `Sandbox/Evidence/nsis-native-experiments/traces/<fresh-name>`. It collects unmodified native results first, adds hooks only to the private stage, and removes that stage after verification. It does not execute an installer or access the host registry.

## Engine input

`trace.tsv` is UTF-8 without BOM, ASCII-only, tab-separated, and LF-terminated. IDs are nonnegative decimal integers with separate state, key, and value namespaces. State 0 is initially empty. There is no header.

| Record | Meaning |
| --- | --- |
| `N id` | Create an empty independent state. |
| `F child parent` | Copy the parent's map into a new child. |
| `W state key value` | Set one registry value. |
| `D state key` | Remove one existing value. |
| `M target source1 source2 ...` | Replace the target with the intersection of all sources, retaining only keys with the same value ID in every source. Read all inputs as they stood before the merge. |

The capture does not emit reclamation records. A consumer may release a non-target input only if it is no longer needed. The reference replay keeps every state readable.

## Oracles and attribution

`merges.tsv` has one row per `M`: `traceLine<TAB>targetId<TAB>keyId:valueId...`. The line number is one-based and pairs are sorted by key ID. An empty map has just the first two columns. `final.tsv` uses the same format for the completed registry. The expected maps come directly from the simulator's dictionaries, not from replaying the trace. `Capture-Verify.ps1` separately applies the flat operations and compares every merge and the final map.

`keys.tsv` rows are `id<TAB>root<TAB>path<TAB>name`. Registry identities are interned with ordinal case-insensitive equality for each component, matching the simulator's hash tables. Each distinct raw spelling is retained as a row, so aliases can repeat an ID. `values.tsv` rows are `id<TAB>value`; value IDs are ordinal and case-sensitive. The symbol columns use Base64 over raw UTF-16LE code units, including unpaired surrogates, NULs, and the empty string.

`attribution.tsv` rows are `traceLine<TAB>entryIndex<TAB>opcode<TAB>rawOpcode<TAB>site`. Entry indexes are zero-based. A merge records its segment start instead of an opcode index; `-1` means the field is unavailable. Writes applied outside decoded opcode dispatch, such as lexical recovery, are labeled separately.

`baseline.json` is the full native `Get-NSISInfo` result from the unmodified stage. `instrumented.json` must be structurally identical. `input.json` records the fixture hash, original simulator hash, and parse options. The Tencent case starts with an explicit empty, complete virtual filesystem; this is a modeled fresh install, not an installer run.

## Projection limits

The trace represents concrete registry values only. The simulator tracks empty registry keys, conditional write history, metadata, and other virtual state separately, so the replay cannot reconstruct the complete native result. Deletions expand real key removals and resets into leaf removals. No-op deletes and empty-key creation do not produce synthetic events. The typed merge compares exact value IDs; PowerShell can consider some different strings equal under its case-sensitive culture comparison. A fixture that hits such a difference fails the snapshot check rather than silently changing its trace.
