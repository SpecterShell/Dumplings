# Managed MSI transforms and patches

See the [family overview](overview.md), [base database layout](cfb-database.md) and [database writer](database-writing.md). These operations inspect or edit database files without installing a product.

## Binary structure

Standalone MSTs use root CLSID `{000C1082-0000-0000-C000-000000000046}`. MSPs use `{000C1086-0000-0000-C000-000000000046}` and contain named MST substorages, patch tables, summary properties and optional media. The summary's transform list selects direct storages in authored order.

```text
MST table stream
+-- uint16 row mask
+-- primary keys and selected fields in column order
`-- next record, without padding

0x0000       delete: primary keys only
0x0003       framing: switch later string references to three bytes
count<<8 | 1 full row
other masks  keys plus selected non-key columns
```

String references begin at two bytes in every table, even when the transform pool has its long-ID flag. A `0x0003` record switches that table's remaining string fields to three bytes. Native generation can place it midway through a table. The managed generator emits it at the start of each affected string table when needed. The reader rejects repeated, dangling or short-pool markers. This framing is separate from the base MSI's fixed-width column vectors.

Binary fields contain a two-byte presence marker. Their bytes live in a separate key-derived stream. Zero scalar fields mean explicit NULL. Omitted columns have no bytes and retain their old values. `_Tables` and `_Columns` records describe table creation, removal and supported trailing column additions before data records are interpreted.

## Parsing behavior

### Generate an MST

`New-MsiTransform` compares complete base and updated MSI databases with the same code page. It generates schema records, scalar changes and changed binary payloads, then writes one new MST. Source files remain unchanged. Identical data returns `HasChanges: false` without creating a file. SummaryInformation changes are outside the MST format and do not count as changes.

Row identity uses the same typed key structure as the batch writer. A change outside the 16-bit masked-column range becomes a delete followed by a full insert. Binary bytes remain borrowed streams. Opaque stream or nested-storage differences fail loudly and never disappear from the output.

Generated summaries explicitly require equal product version and validate product and language. Upgrade-code validation is added when the base declares one. Existing-column definitions cannot change through an MST. Use the direct schema writer for those changes. Microsoft documents the same [generation restriction](https://learn.microsoft.com/en-us/windows/win32/api/msiquery/nf-msiquery-msidatabasegeneratetransformw).

### Apply and view an MST

`Copy-MsiWithTransform` requires proven summary applicability and an explicit supported conflict mask. Table, schema, pool and selected binary changes publish together. `Copy-MsiWithTransformChain` validates each step against the preceding database and retains at most two staged MSI copies. A literal `StorageName` selects one direct MST inside an MSP. Neither command chooses companion transforms or patch order automatically.

`Get-MsiTransformView` returns detached `Table`, `Column`, `Row`, `Data` and `Current` fields for one transform against a base. Composite keys are tab-separated, with a single space for a NULL key component. Binary values project their stream names. Schema rows carry column definitions and ordinals. Repeated field operations fail and are never merged silently. This API does not maintain native cumulative view state. The [native view contract](https://learn.microsoft.com/en-us/windows/win32/msi/-transformview-table) defines these fields.

Low-level native `ApplyTransform` does not establish summary applicability. Native-oracle tests check it separately through `IsTransformValid`. The managed writer retains its explicit applicability gate.

### Sequence MSPs

`Get-MsiPatchSequence` screens up to 127 supplied MSPs against an unmodified base MSI. It pairs the applicable normal transform with its declared `#` companion, preserves legacy order and interprets effective `MsiPatchSequence` family rows. Same-product minor upgrades advance the detached summary identity. Each small update is assigned to the highest compatible version. Native `MsiDetermineApplicablePatches` supplies the read-only comparison for ordering, small-update supersedence, legacy obsolescence and version-phase assignment.

Native patch metadata treats a version-depth flag without a relationship flag as `ComparisonType=None`. DTF's standalone `IsTransformValid` assumes equality in that case. The sequencer models the native metadata rule separately. The standalone writer retains its conservative policy, and generated MSTs explicitly set `NewEqualBaseVersion`. A complete metadata sequence does not establish that its transforms pass the standalone writer's separate gate.

Sequence values contain one through four unsigned 16-bit components. Missing components are zero. All families must be covered before an earlier patch is superseded. Sequenced patches ignore their legacy obsolete-GUID list. Equal or unrelated family sequences can have several valid orders, so the managed result uses stable input order for unconstrained ties.

The documented target-specific row takes precedence over a family's neutral row. A controlled fixture with conflicting neutral and specific values instead causes the native sequencing API to report no valid sequence. The managed reader returns `Indeterminate` for that disagreement. Major upgrades, language changes, ambiguous alternatives and missing companions also produce no usable `OrderedPaths`. Minor-upgrade supersedence is unresolved when it could retire another supplied patch. The flag alone does not block a sequence when no other supplied patch is affected.

Native sequencing can include a minor-upgrade patch whose target version is no newer than the base when its authored conditions permit it. The reader preserves that native result. It does not infer installation or downgrade permission from the target version. Pinned Macrobond patch controls cover older, matching and newer base identities without installing or servicing the product.

## Metadata projection

Patch and transform inspection remains evidence-only. A complete sequence describes the supplied metadata set. It does not account for other installed patches, validate cabinet deltas, execute companion transforms, or service the installed product. Preserve an indeterminate result and its per-patch diagnostic without falling back to filename or version sorting.

## Limits and gaps

Standalone MST input and generated output are capped at 32 MiB. Selected transform reads from an MSP also have a 32 MiB budget, while the enclosing MSP may be up to 1 GiB. MST decoding/generation permits up to 65,536 records and 262,144 cells. Each table and pool/data stream stays within 2 MiB. Patch sequencing also caps retained summary text, transform count and aggregate metadata reads.

Major-upgrade graphs, minor-upgrade supersedence, patch cabinet/file deltas, installed-product servicing, cross-code-page transforms, unsupported conflict bits, cumulative native view state and ambiguous partial shared-binary edits remain open. Existing-column changes are a format restriction (and outside the transform-generator backlog). Opaque storage comparisons bound each qualified path at 4,096 characters and their aggregate text at 4 MiB before allocating paths.

## Implementation mapping

`MsiTransformReader.cs` and `MsiTransformSchema.cs` decode records. `MsiTransformApplicability.cs` evaluates summary conditions. `MsiTransformWriter.cs` and `MsiTransformChainWriter.cs` apply supported records through the batch writer. `MsiTransformGenerator.cs` creates standalone MSTs and `MsiTransformView.cs` projects detached views. `MsiPatchSequencer.cs` handles bounded metadata and family ordering, while `MsiPatchUpgradeSequencer.cs` places minor upgrades and small updates into version phases.

## Representative fixtures

`MSITransform.Generation.Managed.Tests.ps1` compares generated transforms and views with native APIs, including a 66,000-string pool. `MSITransform.Managed.Tests.ps1` covers framing and malformed markers. `MSIPatch.Sequence.Managed.Tests.ps1` covers read-only native sequencing, supersedence, cycles and indeterminate cases. Companion fixtures establish metadata selection and do not represent installable servicing payloads.

## Source references

- [Microsoft: About transforms](https://learn.microsoft.com/en-us/windows/win32/msi/about-transforms)
- [Microsoft: Revision Number Summary property](https://learn.microsoft.com/en-us/windows/win32/msi/revision-number-summary)
- [Microsoft: MsiPatchSequence table](https://learn.microsoft.com/en-us/windows/win32/msi/msipatchsequence-table)
- [Microsoft: Sequencing patches](https://learn.microsoft.com/en-us/windows/win32/msi/sequencing-patches)
- [Microsoft: MsiDetermineApplicablePatches](https://learn.microsoft.com/en-us/windows/win32/api/msi/nf-msi-msidetermineapplicablepatchesw)
