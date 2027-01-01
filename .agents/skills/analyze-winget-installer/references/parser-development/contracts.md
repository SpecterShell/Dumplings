# Parser contracts

## Streams and bounds

Open an installer once per operation and pass parsed layouts or bounded streams. Restore the position of caller-owned seekable streams and never dispose caller-owned streams. Validate offsets, sizes, counts, alignment, checksums, expanded size, destination paths, and recursion depth before allocation or extraction.

Use typed lists, streaming output, and spill-to-disk seekable streams for large content. Avoid unbounded `ReadAllBytes` and accidental PowerShell `Object[]` materialization.

## Managed helpers

Use C# only for mechanical or measured hot paths such as scanning, checksums, transforms, or PE metadata. Keep format policy and evidence composition readable in PowerShell. Do not add an opaque compiled dependency when existing shared sources or pinned libraries suffice.

## Result contract

An installer family can opt into `PartialInspection` with declared evidence groups and a synchronous stream callback. The registry's `InspectPartial` operation requires a named family and bypasses its full-file probe. Keep the result metadata-only, restore the borrowed stream, and never acquire a full-file fallback. See [bounded installer metadata](../workflows/partial-reads.md) for result handling and envelope semantics.

Return the same 14 leading property names in order for shared compatibility semantics: `Path`, `InstallerType`, `ProductCode`, `UpgradeCode`, `DisplayName`, `DisplayVersion`, `Publisher`, `Scope`, `DefaultInstallLocation`, `WritesAppsAndFeaturesEntry`, `AppsAndFeaturesProductCode`, `AppsAndFeaturesInstallerType`, `Diagnostics`, and `UnresolvedFields`. Keep `Diagnostics` as an object array and `UnresolvedFields` as a string array, including when empty. Immediately after those 14 properties, emit a canonical `ContractVersion = 1` `ArpProfile` built with `New-InstallerArpProfile` and `New-InstallerArpEntry` from `Installer.Toolkit` (`State`: `Present` | `Hidden` | `None` | `Unknown`; `IdentityMode`: `Single` | `MultiVariant` | `RandomPerInstall` | `Unknown`; `OwnerKind`: `Product` | `NestedPayload` | `WrapperOnly` | `Unknown`; `Entries`; `UnresolvedFields`). Tag each entry's `DisplayVersionSource` (`Arp`, `PropertyTable`, `PackageMetadata`, `PEFallback`, `Unknown`) accurately, and populate `ArpEntry.UpgradeCode` only when the visible ARP entry itself is MSI/WiX (`WindowsInstaller=1`) or Burn—leave it `$null` for visible `exe` ARP entries even when the outer raw `UpgradeCode` property comes from a hidden MSI. Add family-specific evidence without legacy aliases. Generic EXE parsers return `InstallerType: exe` and identify the implementation with `Family`. Comments such as `# Kachina` belong only in authored YAML and are never runtime values.

For unified inspection dispatch, use `InstallerInspectionContract.psm1` (`New-InstallerInspectionRequest` with ordered `MemberPath` hops and `SourceHint`, `New-InstallerInspectionResult` with `SelectedSlice.SelectionSucceeded`, `Get-InstallerInspectionCacheKey`, and `Invoke-InstallerInspection`) over the existing `Operations.Inspect` registry entrypoint. Downstream WinGet ARP projection (`WinGetArpPipeline.psm1`) requires a valid `ContractVersion = 1` `ArpProfile` and never falls back to legacy flat `AppsAndFeaturesEntries` fields.

Raw `Get-*Info` results and provider-neutral `Get-InstallerAnalysis` results must not expose `SuggestedManifestFields`, `SuggestedManifestVariants`, or another package-provider projection. Preserve source-backed scope, switches, install modes, ARP identity, architecture, dependencies, and unresolved conditions as ordinary parser facts. `Get-WinGetInstallerAnalysis` is the only layer that converts those facts into WinGet suggestions.

Each diagnostic contains `Id`, `Source`, `Message`, `Kind`, `Areas`, `AffectedFields`, `Evidence`, `Scenario`, `Level`, and `IsBlocking`. A parser sets the first seven fields and leaves the last three empty. Use a stable semantic ID such as `NSIS.Extraction.ExternalPayloadRequired`. Do not derive caller behavior from message text. `Kind` describes the condition, while `Areas` and `AffectedFields` describe its impact. Workflow projections may keep recommended actions in `Suggestions` or `SuggestedNextSteps`.

Resolve diagnostics only at a workflow boundary. `FullAnalysis` reports complete static-analysis concerns, `Detection` separates rejected hints from confirmed structural failures, `ManifestAuthoring` marks missing required authoring evidence as blocking, `ManifestUpdate` promotes only fields being refreshed plus installability and security concerns (resolving field-relevant `Information` diagnostics such as random-code removal to `Info`), and `Extraction` treats malformed or unsafe output as blocking. Direct `Get-*Info` functions must not log.

Manifest updating adds `[Installer #n/total]` when logging each entry's messages and deduplicates diagnostics within that entry. Keep parser diagnostics context-neutral so cached evidence can be reused and attributed to every affected installer.

## Match and parse failures

Distinguish "not this family" from "matched family but incomplete or malformed." A declared known type that fails family detection produces a blocking `Mismatch` diagnostic. Missing fields or unsupported substructures after a positive match preserve existing manifest intent and return field-specific diagnostics. Generic candidate detection must prefer strict signatures over broad product strings.
