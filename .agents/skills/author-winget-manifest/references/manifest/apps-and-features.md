# Apps and Features metadata

## AppsAndFeaturesEntries

Add `AppsAndFeaturesEntries` for a meaningful visible ARP mismatch or to preserve a known MSI upgrade code. Relevant differences include:

- ARP `DisplayVersion` is missing, unsortable, contains marketing text, or differs from `PackageVersion`.
- ARP `DisplayName` differs materially from `PackageName` in every authored locale after WinGet name normalization.
- ARP `Publisher` differs materially from `Publisher` in every authored locale.
- The effective installer type differs from the visible ARP entry technology, such as an EXE wrapper registering an MSI.

Rules:

- Omit `DisplayVersion` when it is identical to `PackageVersion`. For new packages whose installed ARP `DisplayVersion` is a clean version string that differs from the upstream tag (such as `4.0.0.0` or `v1.115.0`), use that ARP value as `PackageVersion` and discard `AppsAndFeaturesEntries.DisplayVersion` rather than keeping an override.
- Omit `DisplayName` when the only difference from `PackageName` is a version string that WinGet normalization removes. For example, `7pace Timetracker 1.37.55247` and `7pace Timetracker` normalize to the same package name.
- Retain `DisplayName` when meaningful text survives normalization or when an architecture-bearing ARP name is required for more accurate architecture correlation.
- When an ARP `DisplayName` or `Publisher` is localized, write the evidenced value as `PackageName` or `Publisher` in the corresponding locale manifest; do not duplicate it in `AppsAndFeaturesEntries`. Retain the Apps & Features value only when that locale manifest does not exist.
- Keep the installer's `ProductCode` at installer level. When its only Apps & Features entry repeats that value, remove the entry-level duplicate.
- Independently of ProductCode, remove a sole entry's `DisplayName` or `Publisher` when WinGet normalization makes it equal to `PackageName` or `Publisher` in the default or any additional locale manifest. `Optimize-WinGetManifest` performs these comparisons against every authored localization.
- In a sole Apps & Features entry, remove `InstallerType` when it equals the effective installer type, including a ZIP's `NestedInstallerType`. Retain it when the visible ARP technology genuinely differs from the installer payload type.
- Delete the sole Apps & Features entry if no meaningful fields remain after these independent checks.
- When an `AppsAndFeaturesEntries` item is needed and the **visible ARP entry itself** is an MSI entry (`WindowsInstaller=1`, i.e., `msi` or `wix`) or an explicit `burn` bundle entry, include its evidenced `UpgradeCode`. Do not invent one or substitute a ProductCode, and do **not** include an MSI `UpgradeCode` on an entry whose visible ARP `InstallerType` is `exe` (including hidden-MSI `.msq`, Velopack, or custom EXE keys): WinGet's [MSI ARP helper](https://github.com/microsoft/winget-cli/blob/master/src/AppInstallerRepositoryCore/Microsoft/ARPHelper.cpp) only reads `UpgradeCodes` when `WindowsInstaller=1`, while [ARP correlation](https://github.com/microsoft/winget-cli/blob/master/src/AppInstallerRepositoryCore/ARPCorrelation.cpp) still indexes every manifest `UpgradeCode` as a strong match field.
- For a `wix` or `msi` whose native MSI ARP entry is visible and already matches the manifest, keep an upgrade-code-only item when an upgrade code is known. The upgrade code has no installer-level field.
- If an MSI or wrapper writes a visible EXE ARP entry and hides the native MSI ARP entry, model the visible EXE ARP identity (installer-level `ProductCode` plus `AppsAndFeaturesEntries[0].InstallerType: exe`) without adding the hidden MSI's GUID `ProductCode` or `UpgradeCode`.
- Do not retain an entry merely because an older manifest included redundant fields. Remove it when installer-level and locale fields now match the visible ARP identity and no required mismatch remains.

WinGet's source index stores normalized package names and publishers from the default localization and every additional localization in independent lookup tables. Locale identity values participate in ARP matching without duplication in `AppsAndFeaturesEntries`. Evaluate name and publisher redundancy independently.

`WinGet.Manifest` owns cleanup of redundant fields across the logical model. It does not create missing upgrade codes or infer the visible owner. `WinGet.Update` projects ARP metadata through the family-agnostic `WinGetArpPipeline` (`WinGet.Analysis`) whenever family confidence is high, slice selection succeeds, and the parser reports a `ContractVersion = 1` `ArpProfile` with `State = 'Present'` and `OwnerKind = 'Product'` (unless the task explicitly overrides either `ProductCode` or `AppsAndFeaturesEntries`, which preserves the entire ARP pair). During updates, the pipeline never auto-adds `ProductCode` or `UpgradeCode`, strips stale MSI `UpgradeCode` from visible `exe` ARP entries, removes stale `ProductCode` on `RandomPerInstall` installers, retains `DisplayVersion` with a warning when an absent `DisplayVersion` differs from `PackageVersion` after `WinGetVersion` normalization, and defers `DisplayName`/`Publisher` reduction until after final locale updates. Treat unresolved, low-confidence, or conflicting parser output as evidence to review; the pipeline atomically preserves existing authored ARP in those cases.

## Existing packages

When updating an existing package:

- Read the previous version's manifests before changing field style.
- Preserve established package identifier, casing, locale set, moniker, tags, and installer grouping unless evidence shows they are wrong.
- Compare new installer domains, product codes, upgrade codes, ARP names, and publisher values to previous manifests.
- Treat domain changes and identity changes as security-sensitive and report them before proceeding.
- Block updates that move an existing package from an official publisher domain to an unaffiliated GitHub mirror, personal account, third-party CDN, or aggregator unless the publisher explicitly cross-links that source.
- Do not invent a higher `PackageVersion` from third-party sites when the publisher does not publish that version. This can force `winget upgrade` to run an untrusted installer under an existing package identifier.
