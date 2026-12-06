# Configuration and payload selection

See the [family overview](overview.md) for supported formats and source references.

## Binary structure

### Online URL transformation

For classic all-platform web media, the same suffix rule applies before the query or fragment. `https://example/Product.msi?token=x` becomes `https://example/Product.x64.msi?token=x` for the WOW64 branch. The parser preserves the original URI components.

## Metadata projection

### Configuration encoding

Selector `(0, 3)` identifies the bootstrapper INI. Unicode generations normally store UTF-16LE, sometimes with a BOM. Historical media can use ANSI. Encoding is established from BOM and NUL distribution before key parsing.

The INI is literal configuration (distinct from an executable project model). Values can still contain runtime properties and paths whose final value depends on the target system.

### GeneralOptions

Observed keys include `DownloadFolder`, `ExtractionFolder`, `MainAppURL`, `AllPlatforms`, `ProductCode`, `UpgradeCode`, `DefaultProdCode`, `PackageCode`, `MsiCertData`, `ProductVersion`, and updater settings. Product and package codes can aid correlation, but the selected MSI remains authoritative for Windows Installer identity.

An exact builder version is accepted only from explicit keys such as `AdvancedInstallerVersion`, `BuilderVersion`, or `AIVersion`. `ProductVersion` is the packaged application version. Project schema is reported only from an explicit `ProjectSchemaVersion` or `AipSchemaVersion` value.

### Main package precedence

```text
if MainAppURL is present
  select downloaded main package
else if selector (1, 0) exists
  select direct embedded MSI
else if selector (3, 7) exists
  select compressed archive and derive its MSI path
else
  leave main package unresolved
```

This ordering matters. An embedded MSI-like file does not replace `MainAppURL` evidence.

The same selector tuples can come from the external-resource role table. In that case, the selection is reported as `ExternalMsi` or `ExternalArchive`, and extraction reads the declared sibling without seeking the range inside the launcher.

### Classic platform selection

When `AllPlatforms=true`, the classic bootstrapper derives a `.x64` sibling name for the WOW64 branch. For example, `Product.msi` becomes `Product.x64.msi`, and `Product.7z` implies `Product.x64.msi` after extraction. The base path is selected otherwise.

Fixed-path media does not branch. Validate the selected MSI architecture directly. Current ARM64 packages may use a fixed ARM64 MSI, while an x86 stub under ARM64 can still take the classic `.x64` branch.

### MSI/MSIX operating-system selection

A mixed platform bootstrapper carries the legacy MSI through the ordinary `(1, 0)` route and the modern package through selector `(1, 18)`. `GeneralOptions.AppxVersion` records the minimum Windows version for the modern branch, while `GeneralOptions.AppxPkId` records the compiled MSIX/AppX package full name. The latter can expose package architecture and the package-family-name components without opening the package.

```text
if current Windows version is at least AppxVersion
  install selector (1, 18) MSIX/AppX payload
else
  install the selected MSI payload
```

The outer EXE therefore has two possible installed-state owners. Analyze both nested packages and preserve existing manifest matching fields unless target-OS behavior is represented deliberately. Using only the legacy MSI ProductCode would be incorrect on systems that take the MSIX/AppX branch.

### Prerequisites

The outer catalog proves which prerequisite files are embedded. Selector group `4` stores an uncompressed prerequisite and group `9` stores an LZMA-compressed prerequisite. The catalog does not contain the command lines or detection conditions.

The selected MSI stores those semantics in `AI_PreRequisite` and `AI_AppSearchEx`. `AI_PreRequisite` records the display name, local path or URL, expected size, MD5 value, full/basic/silent command lines, force-install and compression flags, target name, execution order, feature, and missing condition. `AI_AppSearchEx` records the properties and searches referenced by that condition. Analyze these tables through the same selected MSI used for product identity. A different MSI from the payload set may describe different prerequisites.

`MissingCondition` uses Windows Installer conditional-expression syntax. Parse it as an expression; plain text searches over quoted strings and property-name prefixes produce false search associations. The parser reports `MissingConditionAnalysis`, exact referenced `Searches`, and a three-valued `MissingConditionState`. Callers can provide virtual MSI properties to evaluate a target scenario. Unspecified properties remain `Unknown`, and the analysis host is never queried.

Location value `0` is an embedded file, `1` is a download URL, and `2` opens a site. Controlled Advanced Installer 8.6 builds establish option flag `m` as force-install and `z` as LZMA compression. The parser leaves prerequisite elevation unresolved because the table describes child invocation without capturing the child executable's manifest and runtime behavior.

### MSI identity and ARP

#### Builder evidence

Advanced Installer-authored MSIs often retain `AI_*` tables, properties, or custom actions. These structures classify the builder. Summary Information can also record a precise value such as `Advanced Installer 10.3` in `CreatingApp`.

The parser reports `InstallerBuilderVersion` only for an explicit Advanced Installer version in `CreatingApp`. It does not use `ProductVersion`, package filenames, outer PE resources, or arbitrary string-table matches.

#### Package identity

`ProductCode` identifies one MSI product package. `UpgradeCode` groups related products. `PackageCode` identifies a particular MSI database build and is not a WinGet ProductCode. Architecture variants can have different ProductCodes while sharing an UpgradeCode.

#### Visible ARP ownership

The native MSI registration normally writes an entry keyed by ProductCode with `WindowsInstaller=1`. Advanced Installer projects can set `ARPSYSTEMCOMPONENT=1` and write another uninstall key through the Registry table. That custom key can have a non-GUID ProductCode and is classified as EXE-style when `WindowsInstaller` is absent or not `1`.

```text
MSI transaction
+-- native ProductCode entry
|   `-- possibly hidden by ARPSYSTEMCOMPONENT/SystemComponent
`-- optional custom Registry-table uninstall key
    +-- DisplayName
    +-- DisplayVersion
    +-- Publisher
    +-- UninstallString
    `-- WindowsInstaller, usually absent for EXE-style ARP
```

The outer EXE does not prove which entry is visible. Parse the selected MSI and compare registry rows. Use VM deltas when custom actions or downloaded packages can alter registration.

#### Install location

Advanced Installer commonly uses `APPDIR`, but the parser resolves a public directory property only when MSI Directory and component evidence show that it is connected to installed files. Use the returned switch; do not assume `APPDIR` for every package.

### Identity domains

| Identity | Meaning |
| --- | --- |
| Advanced Installer release | Builder version, reported only when compiled configuration or MSI Summary Information records it explicitly. |
| Commercial edition | Free, Professional, Enterprise, or Architect license used at build time. Generated media does not normally preserve it. |
| Project schema | Version of the `.aip` authoring document. Compiled media usually omits it. |
| Bootstrapper format profile | Footer, catalog, configuration, payload, transform, and bootstrapper-ID ABI selected by the parser catalog. |
| Structure version | Integer in the EXE footer. Observed classic media uses `100`; it is not the product version. |
| Application version | Publisher-controlled package version stored in MSI properties, EXE resources, or configuration. |
| MSI ProductCode and UpgradeCode | Windows Installer product and upgrade identities. |
| Custom ARP key | Optional visible EXE-style uninstall entry written while the native MSI entry is hidden. |

The parser reports the selected descriptor's builder range and its separately listed validated versions. A structural match alone does not prove the release falls in that range. The parser does not derive the builder version from the application version.

## Limits and gaps

### Ambiguity policy

If the configuration proves several architecture paths, callers must provide the manifest architecture. If no selector route proves a path, a wildcard can narrow candidates but cannot establish runtime selection. Multiple matching MSI files remain an error.
