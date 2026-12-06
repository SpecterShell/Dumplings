# Inspect or edit an MSI database

[Back to MSI and WiX analysis](workflow.md#static-analysis)

## Choose the reader

Load the `Installer.MSI` owner through [Load Dumplings plugins](../../../../use-dumplings-functions/references/plugin-loading.md). Use `Get-MsiInstallerInfo` for Windows DTF inspection and `Get-MsiManagedInstallerInfo` for **base** MSI metadata without DTF.

```powershell
$Info = Get-MsiManagedInstallerInfo -Path $InstallerPath
$Info | Select-Object ProductCode, UpgradeCode, InstallerBuilder, InstallLocationSwitch, Diagnostics
```

For registry and pipeline dispatch, select `Installer.MSI`. Its default full reader is `Native`; set `Reader: Managed` on that row for base inspection without DTF. `InspectPartial` always uses the portable reader for base properties and optional summary. `Expand` always uses the managed extractor and does not fall back to Windows for unsupported media. See [bounded partial reads](../../workflows/partial-reads.md) for the result contract.

## Read selected tables and streams

Use `Get-MsiTableData` when the authoring decision needs typed rows beyond the shared classifier's projection. Check `Status` before using the result.

```powershell
$Stream = [IO.File]::OpenRead((Get-Item -LiteralPath $InstallerPath).FullName)
try {
  $Data = Get-MsiTableData -Stream $Stream -Table Directory, Component
  if ($Data.Status -ceq 'Complete') { $Data.Tables }
  else { $Data | Select-Object Status, Reason, Diagnostic }
} finally { $Stream.Dispose() }
```

Use the [database internals](../../internals/msi-wix/cfb-database.md#parsing-behavior) for named streams, ZIP members, and one-table queries. These calls answer specific static questions; they do not run installer actions or prove the installed state.

## Handle transforms and patches

For transformed metadata, the Windows DTF command accepts `-TransformPath` or `-PatchPath` with the intended base MSI. The patch path reads by applying extracted database transforms. It does not sequence patches, apply file deltas, or service a product. Do not present an unmodified managed base read as the transformed view.

Use [managed MST/MSP inspection and copy writing](../../internals/msi-wix/cfb-database.md#limits-and-gaps) when the question is about a specific table, transform, patch storage, or review copy. Keep authored record evidence separate from applicability and installed state. When an edit is requested, start with `-WhatIf`, validate the new copy separately, and treat it as unsigned. Use the original vendor artifact for manifest identity and integrity checks.

Use `Get-MsiTransformView` for one detached transform diff against a base. `New-MsiTransform` creates an MST from two same-code-page databases. `Get-MsiPatchSequence` screens a bounded set of small updates and supported same-product minor upgrades without applying them. Treat an indeterminate sequence as unresolved. Read [transform and patch internals](../../internals/msi-wix/transforms-and-patches.md) before interpreting these results as anything beyond database evidence.

```powershell
$Diff = Get-MsiTransformView -Path $BasePath -TransformPath $TransformPath
$Transform = New-MsiTransform -BasePath $BasePath -UpdatedPath $UpdatedPath -DestinationPath $NewTransformPath -WhatIf
$Sequence = Get-MsiPatchSequence -Path $BasePath -PatchPath $PatchPaths
if ($Sequence.Status -ceq 'Complete') { $Sequence.OrderedPaths }
else { $Sequence.Patches | Select-Object Path, Outcome, Diagnostic }
```

## Compare with native Windows Installer

For a review copy with an explicit schema edit, use `Copy-MsiWithSchemaChanges`. It supports creation, deletion, nullable trailing additions and a full `Alter` schema with explicit rename mappings. Optional ordered row changes publish with the schema in one transaction. Read the [database-writing contract](../../internals/msi-wix/database-writing.md) before choosing column types. It does not validate foreign keys, execute installer actions or replace a vendor artifact for submission.

Use the [DTF overload guidance](../../internals/msi-wix/cfb-database.md#limits-and-gaps) for a native database comparison. Compare against the same base or sidecar selection. An oracle comparison for one database operation does not establish full Windows Installer parity.
