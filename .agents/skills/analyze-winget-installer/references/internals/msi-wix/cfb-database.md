# MSI CFB and database internals

See the [family overview](overview.md) for supported formats and source references.

## Binary structure

```text
CFB document
+-- 512-byte CFB header
|   +-- D0 CF 11 E0 A1 B1 1A E1   signature
|   +-- sector shifts and FAT roots
|   `-- DIFAT entries
+-- FAT / DIFAT / mini-FAT sectors
+-- directory stream
|   `-- Root Entry + storage/stream records (UTF-16LE names)
`-- Windows Installer streams
    +-- _StringPool / _StringData
    +-- SummaryInformation
    +-- encoded table streams       Property, Directory, File, Component, ...
    `-- embedded Binary/Icon/cabinet streams
```

```text
CFB header
Offset  Size  Field
------  ----  -------------------------------------------------
0x00    8     Magic: D0 CF 11 E0 A1 B1 1A E1
0x08    16    CLSID (normally zero in header)
0x18    2     Minor version, uint16 LE
0x1A    2     Major version, uint16 LE
0x1C    2     Byte order: FE FF (little-endian)
0x1E    2     SectorShift, uint16 LE
0x20    2     MiniSectorShift, uint16 LE
...     ...   FAT, directory, mini-stream, and DIFAT locations/counts
```

The root directory CLSID distinguishes MSI-family documents: `{000C1084-0000-0000-C000-000000000046}` for installer databases, `{000C1086-0000-0000-C000-000000000046}` for patches, and `{000C1082-0000-0000-C000-000000000046}` for transforms.

## Parsing behavior

MST table streams use sequential records and omit the base MSI's column vectors. The supplied base catalog defines column order and scalar types. Each table starts with two-byte string references. A `0x0003` framing record switches subsequent references in that table to three bytes, provided the transform pool has its long-ID flag. See [transform framing and writing](transforms-and-patches.md).

```text
Table-stream-relative offset  Size       Field
----------------------------  ---------  -------------------------------------------
0                             2          Record mask, uint16 little-endian
2                             variable   Present scalar values in base column order
next                          2          Next record mask, without alignment padding

mask == 0                  primary keys only: delete evidence
mask == 0x0003             switch subsequent string references to three bytes
mask bit 0 set             full row: high byte is the base column count
other nonzero mask         primary keys plus the columns selected by mask bits
```

Values use the transform's string IDs or the column's two- or four-byte integer encoding. A present zero is null, while an absent column has no bytes in the record. Binary fields use a two-byte 0/1 presence marker and retain a detached key-derived stream reference. The reader preserves these distinctions and rejects unsupported mask forms. MSP summary inspection resolves the authored list of direct transform storages and never assumes the first directory entry is the target. Neither layout proves applicability to a particular installed product.

Schema records are decoded before data records. `_Tables` full records create a table and key-only records drop it. `_Columns` full records contain `Table`, `Number`, `Name` and `Type`. A zero encoded Number in a new table's column record means append the next ordinal. Existing-table additions retain the original column prefix and must be nullable non-key fields. Unsupported column mutations return no partial row evidence. The result exposes these operations under `SchemaChanges`, while data records use the resulting column layout.

Native application can persist an empty new table with the column flag `0x0100` cleared. The managed reader preserves RawType and derives the physical type from the width and string/binary bits. Native column-definition strings and SQL reads confirm that these empty columns retain their types. Do not reject such tables solely because that flag is absent.

The managed reader in `Installer.MSI/Source/Managed/MSI` uses the same bounded CFB member for local and range-backed streams. `Get-MsiTableCatalog` reads the persistent schema. `Get-MsiTableData -Table Directory,Component` reads only the requested tables and their referenced strings. `Get-MsiManagedInstallerInfo` projects a base database without Windows Installer. `Get-MsiStreamCatalog` returns addressable root stream names and lengths without reading their payload chains. It excludes table streams and nested storages. `Export-MsiStream` reads one exact name into a new file with separate limits for output bytes (128 MiB by default) and cumulative reads (160 MiB by default).

```text
Table stream, with R rows and column widths W0, W1, ...
+----------------------+ byte 0
| Column 0: R * W0      |
+----------------------+ byte R * W0
| Column 1: R * W1      |
+----------------------+
| Further columns      |
+----------------------+
Cell (row r, column c) offset = R * sum(W before c) + r * Wc
```

String columns contain 2- or 3-byte little-endian IDs into the shared string pool. Integer columns contain 2 or 4 bytes. Zero denotes null. Decode nonzero integers by subtracting `0x8000` for 16-bit storage or XORing `0x80000000` and interpreting the result as signed for 32-bit storage. A binary column contains a 2-byte presence marker. Its logical stream name is the table name followed by each key value, separated by dots. The row reader returns that reference without reading its payload.

An absent data stream for a declared table represents an empty table. A requested table absent from the catalog produces incomplete evidence. Requests are atomic: a malformed requested table returns no row sets. The reader shares one string pool and decoded-string cache for the operation. Each table is capped at 2 MiB and 65,536 rows, and each request at 1,048,576 cells, in addition to the logical byte budget.

`Expand-MsiManagedInstaller` maps `File`, `Component`, `Directory` and `Media` rows to authored target-relative files from local loose media or stored/MSZIP cabinets. It returns absolute paths in File sequence order. Limits default to 4 GiB of selected output and 4 GiB of decoded data per cabinet, with a 128 MiB cap on each embedded cabinet before cabinet decoding. LZX, Quantum and linked cabinets are unsupported here. There is no native fallback, condition evaluation, or custom action execution.

`Get-MsiZipPartialInfo` reads base properties and optional summary from one exact MSI path in a classic single-disk ZIP. Stored members are read in place. Deflated members require explicit `MaximumSpoolBytes` permission for both packed and expanded lengths, then the decoded length and CRC32 must match. The outer stream is borrowed and the spool is disposed. The 8 MiB default MSI logical read budget does not cover the outer ZIP or decompression; bound network work separately. The classic ZIP directory is limited to 16,384 entries and 4 MiB. Unsupported ZIP layouts throw, and a stored-member read does not verify its complete CRC or the archive hash.

### Query one base table

Use `Find-MsiTableRow` for a one-off query or `New-MsiTableQuery -Table File` to build a reusable plan. Append clauses in this order: `Where`, `OrderBy` followed by any `ThenBy` keys, `Select`, `Skip`, then `Take`. Omit any unneeded clause. All `Where` predicates must match. `Select`, `Skip`, and `Take` each appear at most once. Each clause method returns a new plan, so two branches can share a starting plan without affecting each other. A call such as `Take(10).Where(...)` throws and refuses to move the filter ahead of the limit.

```powershell
$base = (New-MsiTableQuery -Table File).Where('Sequence', 'Gt', 0)
$page = $base.OrderBy('Sequence').Select('File', 'Sequence', 'FileSize').Skip(10).Take(20)
$evidence = $page.Read($stream)
if ($evidence.Status -eq 'Complete') { $evidence.Tables[0].Rows }
```

The read defaults are offset `0`, length through the end of the source, and an `8MB` logical byte budget. Pass offset, length, and budget positionally for a bounded member. The caller owns the stream, and the reader leaves it open and restores its position when the source allows it. Check `Status` before using the tables: an incomplete read returns diagnostics and no tables. A complete query with no matching rows still returns the selected schema.

The reader decodes the full selected table within the existing byte, row, and cell limits before evaluating the plan. `Take(0)` returns only the projected schema after validation. Projection and paging change only the output and still read the full table bytes. `Where-MsiRow`, `Sort-MsiRow` and `Select-MsiColumn` build the same plans in a PowerShell pipeline; they take and return plans (never rows). The plan does not cache decoded rows, stream rows, support joins or SQL, or implement `IQueryable`.

## Metadata projection

WiX, Advanced Installer, and InstallShield are authoring systems over the same MSI storage. Builder classification, architecture, product identity, upgrade identity, install location, and visible ARP behavior come from table and property evidence (there is no distinct outer file magic).

## Limits and gaps

When using DTF as a Windows oracle, pass `[Microsoft.Deployment.WindowsInstaller.DatabaseOpenMode]::ReadOnly` to the database constructor. A string such as `'ReadOnly'` can select the `Database(string, string)` overload and create an output database with that name. See the [DTF constructor contracts](https://docs.firegiant.com/wix/api/wixtoolsetdtfwindowsinstaller/database/). This does not apply to the managed reader, which never opens an MSI through DTF.

Validate CFB sector geometry, chain termination, directory records, stream sizes, string indexes, table schemas, and embedded stream ranges. Route MSP and MST CLSIDs separately. Do not treat them as installable MSI packages.

`Copy-MsiWithCreatedStream`, `Copy-MsiWithStreamReplacement` and `Copy-MsiWithDeletedStream` create, resize or remove ordinary root streams in a new file. The writer reuses free entries and appends directory, FAT and DIFAT sectors when needed, within a 1 GiB file limit. Existing allocation sectors stay in place. New FAT locations fill the header's 109 entries, then DIFAT sectors with `(sectorSize / 4) - 1` locations and a final next-sector pointer. Metadata sectors count toward the output limit before publication. `New-MsiDatabase` creates a v3 or v4 database without a template. `Copy-MsiWithCompaction` repacks live streams and storages. See [database writing](database-writing.md) for table, pool, schema and encoding transactions.

CFB directory records are 128 bytes. The first 64 bytes hold the NUL-terminated UTF-16LE name, followed by its 2-byte length at offset 64, object type at 66, color at 67, sibling IDs at 68 and 72, child ID at 76, metadata through 115, first-sector ID at 116 and 8-byte stream length at 120. Root creation/deletion rebuilds the root's sibling tree using length-first comparison and a pinned Unicode 5.0 BMP mapping with the [Windows CFB exceptions](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-cfb/c46d0ecf-3836-4a3b-b379-339ab6a11589). Surrogate units remain unchanged. Modern .NET casing can produce a tree that Windows cannot search. Creation also checks decoded logical names against noncanonical literal streams exposed by native `_Streams`. Nested directory IDs, child links and metadata remain unchanged. Removed records are cleared, but their old payload bytes are not securely erased. See Microsoft's [directory definitions](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-cfb/60fe8611-66c3-496b-b70d-a504c94c9ace) and [ordering rules](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-cfb/d30e462c-5f8a-435b-9c4c-cc0b9ea89956).

`Copy-MsiWithInsertedRow` and `Copy-MsiWithDeletedRow` rebuild a declared table's data stream when its row count changes. An insertion can create that stream when it is absent. Persistent rows use encoded primary-key order, sorting by string IDs (never lexical string order). The writer updates the shared pool with the table, preserves unaffected IDs and checks persistent references before removing an affected string's last use. Empty tables retain a zero-length stream. Scalar changes preserve unchanged binary fields, and row deletion can remove an unshared payload. Direct row changes do not alter the schema or validate foreign keys or `_Validation` rules.

`Copy-MsiWithTableChanges` decodes each changed table into an operation-local key index, applies ordered inserts, updates, deletes and explicit `Rekey` operations, then plans column vectors and shared pool changes before publishing one copy. Omitted update fields stay unchanged, while explicit null clears nullable cells. Transient values do not acquire persistent string IDs. Multiple distinct inputs share a bounded lookup index that preserves the first matching source ID. Single-row commands use this same planner.

`Copy-MsiWithSchemaChanges` supports `Create`, `Drop`, `Append` and `Alter`. `Alter` supplies the full resulting schema and maps existing columns by name or `SourceName`. It can rename, reorder, remove or constrain columns and change integer widths after validating existing values and key uniqueness. Optional row edits use the resulting schema in the same transaction. Appended fields are nullable non-key columns. The writer does not enforce `_Validation` or foreign keys. Existing-column mutations belong to direct database editing because Windows Installer cannot encode them in an MST.

`Copy-MsiWithTransform` feeds supported MST records into that transaction. It borrows the writer's open base source for schema and applicability reads. Transform validation, row decoding and selected payload reads share one container context and byte budget. It requires proven summary conditions, an explicit supported error mask and matching code pages. Full rows are inserts and can create data streams for declared empty tables. Authored flags `0x0001`, `0x0002` and `0x0010` skip a duplicate insert, missing delete and missing update respectively. A skipped insert retains the existing row, and a skipped update does not create one. Table-conflict flags `0x0004` and `0x0008` suppress creation of an existing table and deletion of a missing table. Other bits fail before publication.

`SchemaChanges[].Suppressed` preserves the authored DDL as evidence without adding it to the write transaction. Suppressed creation decodes incoming records using the authored columns, then maps values into the unchanged target layout. Column names, storage flags and key membership must match a target prefix. Text width, nullability and localization may differ. Target-only suffix columns must be nullable and non-key. Applied values are validated against the retained target, after row-conflict suppression. Over-width text is deliberately rejected even though native MSI can store it. Other incompatible or missing columns fail without publication. Ignoring missing-table deletion does not create a catalog entry or data stream.

Supported MST schema operations create or drop persistent tables and append nullable non-key columns. Catalog rows, table vectors, string references and binary payloads publish together. Binary rows permit one non-key binary column and use `Table.Key1.Key2` logical stream names. Nullable keys retain empty segments, such as `Blob..1`. Scalar-only edits preserve shared streams from dotted key collisions. Ambiguous partial deletion/replacement is unsupported, while removing all selected owners can remove the stream once. The copy planner preserves unchanged payloads and rejects missing references or unclaimed transform payloads. String IDs widen atomically across all persistent tables when needed. Existing-column mutations, multiple binary columns, opaque streams and nested transform storages remain outside MST application.

The default input is a standalone MST up to 32 MiB. `-StorageName` selects one literal direct MST storage, including any authored `#` prefix, inside an MSP up to 1 GiB. Selected reads remain limited to 32 MiB. This does not apply companion transforms, choose patch order, decode file deltas or service a product. Outputs must be treated as unsigned.

`Copy-MsiWithSummaryProperties` edits OLE SummaryInformation through the same atomic writer. It accepts selected typed strings, integers and UTC FILETIMEs, preserves omitted raw records, and limits the source and output to 64 KiB. An explicit `-CodePage` permits creation of a missing property set. On an existing stream it must match the authored code page. Use the [plugin reference](../../../../../../Modules/Dumplings.Plugins/Plugins/Installer.MSI/README.md#edit-summary-properties) for supported names and exclusions.

`Copy-MsiWithBinaryCellEdit` uses the table-change planner for the row marker and stream ownership checks. Clearing a nullable cell removes its unshared stream. `Copy-MsiWithInsertedBinaryRow` inserts a new key into a declared table and writes its non-key binary column in the same transaction. It takes the typed scalar row separately from the binary column and payload path. The payload in either command stays file-backed, is capped at 128 MiB, and can be empty without becoming null. Duplicate keys, ambiguous ownership and unclaimed conflicting root streams are rejected before publication.

`Copy-MsiWithTransformChain` reuses the single-transform writer for 1 to 32 transforms in the requested order, including explicitly selected direct MSP storages. Each intermediate database supplies the next step's schema and applicability evidence. Two alternating sibling files bound staging to two additional MSI copies. The final destination is published only after all steps succeed, and failed chains remove both staged paths. This trades repeated disk copying for reuse of the tested writer without retaining whole databases in memory. It does not select patch order or apply file deltas.

`Get-MsiPatchTableData` reuses the base table decoder under an explicit MSP-only root check. It reads authored root tables such as `MsiPatchMetadata` and `MsiPatchSequence` with typed values and nullable keys intact. These are separate from the patch's embedded transform streams. The result remains evidence-only with `PatchApplied: false`. Missing or malformed requested tables return no row sets. Reading sequence rows does not establish the effective patch order or service a product.

`Get-MsiPatchCatalog` inventories MST and MSP storages and streams. `Get-MsiTransformData` decodes supported schema, scalar and binary-reference evidence against the intended base MSI schema, including a named direct transform inside an MSP. Presence masks distinguish omitted columns from explicit nulls. Full-row evidence does not determine whether the base already contains that key. `Get-MsiPatchMetadata` reads MSP summary conditions and ordered embedded-transform summaries. `Get-MsiTransformApplicability` evaluates supported summary conditions against the unmodified base and retains missing or unsupported conditions as indeterminate. It does not apply transforms or establish patch sequencing. See the [MSI plugin reference](../../../../../../Modules/Dumplings.Plugins/Plugins/Installer.MSI/README.md) for exact contracts and limits.

Use [transform and patch operations](transforms-and-patches.md) for managed MST generation, detached transform views and bounded MSP sequencing, including supported same-product minor upgrades. Complete sequencing evidence does not validate payload deltas or service an installed product.
