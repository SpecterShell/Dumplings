# InstallShield classification

[Back to the InstallShield workflow](workflow.md)

## Classify and parse the InstallShield variant

Select `Installer.InstallShield` through [plugin loading](../../../../use-dumplings-functions/references/plugin-loading.md). The EXE parser is separate from the MSI owner. For the full facade's selected-MSI metadata or binary `.ism` queries, stage `Installer.MSI` and its dependencies and use Windows DTF. Selecting the managed `msi` registry reader elsewhere does not switch this facade to managed MSI.

```powershell
$Info = Get-InstallShieldInfo -Path $InstallerFile -DestinationPath $ScratchPath
$Info | Select-Object ContainerFormat, Variant, InstallShieldProjectType, InstallShieldRelease
$Info.InstallShieldStructuralRoutes | Format-Table RouteId, Layer, FormatVersion, SupportStatus
```

Keep project model, likely builder release, and structural routes separate. A later wrapper can carry an older cabinet or script engine, and an unmapped or contradictory release does not change dispatch. Use the [release domains and confidence levels](../../internals/installshield/versions-and-generations.md#version-domains). Read `SchemaVersion` from a [structured project](../../internals/installshield/project-model.md#schema-version) (never from a string in shipped media).

A reusable InstallShield 3 engine identifies a runtime only and never a product. Find the actual Setup30 media and script before assigning identity. For external launchers, keep the canonical direct media alongside `setup.exe`. The parser checks the [external-media relationship](../../internals/installshield/containers.md#external-media-acceptance); it does not search the surrounding download folder. For PackageForTheWeb, inspect `PackageForTheWebInfo.LaunchChain`. The configured nested command line is never an outer SFX switch.

For Basic MSI or InstallScript MSI, read `MsiPayloadSelection` and reuse `SelectedMsiInfo` if available. `Get-InstallShieldMsiInfo -Installer $Info` resolves the selected MSI for the full view. An authored `Setup.ini` selection takes precedence over a `-Name` pattern. Use an explicit reviewed name only when other evidence identifies an unresolved payload; do not pick the first of multiple MSIs. Keep an external sibling path distinct from an extracted payload. See [exact MSI selection](../../internals/installshield/containers.md#exact-msi-selection).

The family registry exposes `Selected-Msi` for the path-based DTF view and rejects that operation for suites. Its `InspectPartial` field `Msi` is a different, portable base-database route: one supported type-4 Unicode overlay, one authored root `Setup.ini` selection, an explicit spool budget, and an injected MSI reader. It does not fall back to full extraction or inspect external media or suite parcels. Follow [bounded reads](../../workflows/partial-reads.md) and the [InstallShield partial contract](../../internals/installshield/containers.md#exact-msi-selection).

Use `Expand-InstallShieldInstaller` for a selected embedded file and `Expand-InstallShieldCabinet` for an identified proprietary media catalog. Specify an extraction destination and a noninteractive collision action. Keep temporary paths out of the authoring result unless you deliberately retained them. The full `Selected-Msi` facade clears paths into its own removed scratch tree.

When the publisher offers both artifacts, follow [EXE versus MSI selection](../../../../author-winget-manifest/references/package/artifact-selection.md#choose-between-exe-and-msi). Keep the wrapper if the selected MSI needs an `InstallShieldLauncherRequirement`, transform, prerequisite or other launch behavior not present in the direct route. The runtime verifier provides launcher-contract evidence only and does not prove embedded InstallScript bytecode. For embedded custom actions, reuse [the MSI script evidence](../../internals/installshield/msi-custom-actions.md#limits-and-gaps).

For Advanced UI, use `AdvancedUiInfo` and `SuitePackages`. Match `SuiteId` and suite ARP separately from the exact parcel targets. Use `Get-InstallShieldAdvancedUiPackageEligibility` with target facts before analyzing [local eligible or unresolved parcels](../../internals/installshield/advanced-ui.md#limits-and-gaps). `Unknown` is a candidate, `False` excludes it for those facts, and detection conditions do not decide eligibility. Neither the suite catalog nor a silent parcel command proves that all suite events or children are unattended.

Use the release-selected prerequisite references (a `.prq` file alone is insufficient). `Get-InstallShieldPrerequisiteInfo` can evaluate a definition using caller-provided evidence, never the host registry or filesystem. See [prerequisite conditions and privilege evidence](../../internals/installshield/prerequisites.md#installation-conditions). A selected administrative prerequisite without a silent command is still an unattended-install risk.

Treat `RequestedExecutionLevel` and `ElevationRequirementEvidence` as evidence about the outer invocation. A PE `requireAdministrator` request or exactly matched administrative prerequisite identifies a boundary to test; machine scope or a clear MSI Summary Word Count bit 3 alone cannot establish it. Author elevation through the [shared policy](../../../../author-winget-manifest/references/manifest/defaults-and-return-codes.md#elevationrequirement) after checking the actual route. `Vertexshare.WebpConverter` is an observed negative case. `AFAS.ProfitCommunicationCenter.7`, `AFAS.ProfitCommunicationCenter.8`, `NorconsultDigital.ISYLinker`, `Thorlabs.ThorlabsDeviceSDK`, and `Thorlabs.TSP01` are prerequisite or elevation-sensitive examples; do not generalize them as rules for the family.

For InstallScript-only media, reuse `InstallScriptInfo`. Distinguish a project GUID from a key actually registered by the compiled maintenance path. Read the [bytecode and ARP evidence](../../internals/installshield/installscript-bytecode.md#metadata-projection) and [silent checks](analysis.md#validate-silent-support-and-nested-behavior); do not project conditional cabinet effects or `setup.iss` application metadata into the manifest.

## Source references

See the [internals source references](../../internals/installshield/overview.md#source-references) for ISx, cabinet and script formats, and release evidence. ISx is a format reference only and is never an executable dependency. The [schema mapping discussion](https://stackoverflow.com/questions/29690042/find-installshield-version-used-for-creating-an-ism-file), [historical release notes](https://zzz.buzz/notes/links-to-installshield-downloads-and-documentation/), and [reverse-engineering notes](https://hackmag.com/coding/installshield-reverse) are secondary sources without fixture coverage.
