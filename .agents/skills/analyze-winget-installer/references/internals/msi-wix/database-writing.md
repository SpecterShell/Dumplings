# Managed MSI database writing

See the [family overview](overview.md) and [CFB layout](cfb-database.md). The managed writer creates review copies without invoking Windows Installer. Treat edited vendor packages as unsigned and never substitute them for the publisher's manifest artifact.

## Binary structure

The copy writer retains the existing allocation layout where possible. The fresh writer used by creation and compaction plans a new layout:

```text
CFB v3 or v4
+-- header                    512-byte header padded to one sector
+-- regular streams           streams >= 4096 bytes
+-- root mini stream          64-byte slots for smaller streams
+-- mini-FAT
+-- directory                 128-byte records
+-- FAT
`-- DIFAT                     extra FAT locations after 109 header slots
```

Sector size is 512 bytes for v3 and 4096 for v4. All integers are little-endian. Stream lengths, directory slots, FAT and DIFAT counts are planned before writing. Both paths cap the complete output, including allocation metadata, at 1 GiB. Native comparisons cover the first v4 DIFAT with five 96 MiB streams. A second v4 DIFAT sector would require a file beyond this writer's limit.

`MsiCompoundWriter` streams payloads through a pooled 64 KiB buffer. Compaction preserves live streams, nested storages and their directory metadata while rebuilding allocation chains and sibling links. It removes unreachable allocation bytes from the copy. It does not erase the source or remove unused bytes within a live stream.

## Parsing behavior

### Schema and row transactions

`Copy-MsiWithSchemaChanges` and `Copy-MsiWithTableChanges` share the batch planner. It decodes each affected table once, indexes typed primary keys and validates the resulting table before publication. Optional row changes run after schema changes. A failed plan leaves no destination.

`Alter` describes the complete resulting schema. Same-name columns retain their values. `SourceName` maps a renamed field to its old column. Omitted old columns are removed, and unmatched new columns receive NULL. Existing values must satisfy the new width, nullability, integer range and key uniqueness. Text, integer and binary types are not coerced into each other. Each call permits one schema declaration per table.

`Rekey` identifies a row through its complete old `Key` and changes only key fields listed in `Values`. An ordinary `Update` still cannot change keys. Key-derived binary stream names move with the row, using borrowed source streams and avoiding payload-sized arrays. Shared or cross-table aliases remain protected from partial destructive edits.

`New-MsiDatabase` starts with a minimal MSI-class CFB containing `_Tables`, `_Columns`, `_StringPool` and `_StringData`. It accepts an explicit code page, optional schema and row changes, and a 512- or 4096-byte sector size. It does not invent product identity, installation actions or summary properties. A readable database need not be an installable package.

### String pools

```text
_StringPool-relative offset  Size  Field
---------------------------  ----  ---------------------------------------
0                            4     Code page, bit 31 enables long IDs
4                            4     uint16 byte length + uint16 references
next                         8     Extended entry: 0, references, uint32 length

_StringData
+-- encoded bytes for logical ID 1
+-- encoded bytes for logical ID 2
`-- further values, without terminators
```

Each extended entry occupies one logical ID. Replacing its final use leaves one logical hole. Unaffected IDs and raw strings remain stable. New strings and each pool/data stream are capped at 2 MiB, subject to the declared column width and encoding. Reference counts that cannot be updated safely are rejected.

When a new ID no longer fits in two bytes, the writer changes the pool flag and rewrites every persistent table's string vectors, including untouched tables and both catalogs. Integer and binary vectors retain their raw encodings. Cell, row, schema and MST application paths share this migration.

### Code-page conversion

`Copy-MsiWithCodePage` decodes and re-encodes stored strings losslessly while preserving logical IDs, reference counts and reference width. An unmappable value, NUL or oversized result fails before publication. Target page `0` selects ASCII-only neutral output and ignores the host's current ANSI page.

Database and SummaryInformation code pages are independent. Summary bytes stay unchanged unless `-IncludeSummaryInformation` is supplied. That switch requires an existing summary and transcodes its supported text properties with the page field. Opaque encoding-dependent variants and a read-only summary fail explicitly. Setting native SummaryInfo.CodePage alone reinterprets old bytes, so native comparison fixtures must save and reassign the text values when changing that page.

## Performance considerations

Creation and compaction plan allocation metadata before streaming payloads through a pooled 64 KiB buffer. Binary edits and rekeys borrow bounded streams without retaining payload-sized arrays. MST generation retains two bounded table snapshots and compares payload hashes without loading complete files. Measure metadata allocation separately from payload bytes, and test a large live-stream copy as well as repeated small edits. A small post-GC delta alone does not bound peak working set or cumulative allocation.

## Limits and gaps

Copy writers preserve the source, require a new destination and publish through a sibling temporary file. Payloads are limited to 128 MiB each and remain stream-backed. Table, string-pool and string-data streams are limited to 2 MiB each. Batch operations accept up to 65,536 changes, 512 affected tables and 1,048,576 decoded cells.

String-reference edits reject affected authored counts of zero or `0xFFFF`, and increments that exceed a 16-bit count. A saturated count does not provide the exact usage needed for safe last-reference removal. Unaffected strings retain their raw counts. Supporting edits to these strings requires a separately qualified full reference census or another source-backed policy.

Foreign keys, `_Validation`, arbitrary SQL, multiple binary columns and ambiguous partial shared-stream edits remain open. Local Windows/Linux controls produce byte-identical creation, mutation, transcoding, compaction and MST outputs, including wide string references. Hosted cross-platform qualification remains open. A logical edit does not run custom actions, sign the package, service a product or prove installation behavior.

## Implementation mapping

`MsiCompoundWriter.cs` owns creation and compaction. `MsiSchemaWriter.cs` owns schema mapping, `MsiBatchWriter.cs` owns row transactions, `MsiBinaryWriter.cs` owns payload edits, and `MsiStringPoolWriter.cs` owns references, extended entries and database transcoding. `MsiSummaryWriter.cs` handles OLE summary properties. Public commands and path resolution live in `MSIPartial.psm1`.

## Representative fixtures

`MSIWrite.Mutations.Managed.Tests.ps1`, `MSIWrite.Encoding.Managed.Tests.ps1` and `MSIWrite.Creation.Managed.Tests.ps1` compare complete schemas, typed rows and stream hashes with native controls. `MSIWrite.Difat.Managed.Tests.ps1` is an opt-in large v4 test using `DUMPLINGS_RUN_LARGE_MSI_WRITER_TESTS=1`. Its files remain under `$TestDrive`.
