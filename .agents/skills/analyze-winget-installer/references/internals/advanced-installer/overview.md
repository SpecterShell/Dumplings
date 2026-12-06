# Advanced Installer internals

Advanced Installer is an authoring system that emits several unrelated Windows package forms. A project can produce a direct MSI, an MSI with external cabinets, an EXE bootstrapper around an MSI or MSIX, a web bootstrapper, a prerequisite launcher, or a Suite Installer MSI. The output type determines which runtime owns package selection, command-line handling, and Apps & Features registration.

Use the [Advanced Installer workflow](../../families/advanced-installer/workflow.md) for WinGet authoring. This directory describes the build output and runtime that the parser reconstructs.

## Supported formats and variants

### Architecture

#### Authoring layer

An `.aip` file is the editable project. It stores product properties, files, components, dialogs, prerequisites, build definitions, launch conditions, signing settings, and package-output options. Its schema changes with the builder and can be upgraded when opened by a newer release.

Compiled media is not a copy of the project. The compiler lowers project data into MSI tables, bootstrapper configuration, resource catalogs, and nested payloads. Most authoring-only data and the commercial license edition disappear.

#### Output layers

```text
application source files
  -> MSI compiler
      -> Property, Directory, Component, File, Registry, Upgrade, and AI_* tables
      -> cabinets or loose files
      `-> Summary Information
  -> optional EXE compiler
      -> PE launcher
      -> bootstrapper INI
      -> catalog records
      -> embedded archives/packages
      `-> footer
```

A direct MSI bypasses the EXE format completely. An EXE can carry one MSI, an architecture pair, an MSIX choice, an LZMA/7z archive containing the package, prerequisites, or only a URL to external media.

#### Runtime ownership

The bootstrapper owns package discovery, prerequisite processing, architecture selection, language selection, extraction, and child invocation. Windows Installer owns the transaction and native MSI ARP registration after the selected MSI starts. A custom MSI Registry row can hide the native entry and create a visible EXE-style entry.

Suite Installer output uses another model. Its MSI contains a suite package graph and must stay under MSI analysis. A direct MSIX/AppX package stays under MSIX/AppX analysis. The presence of Advanced Installer strings does not turn those files into `ADVINSTSFX` media.

#### Architecture domains

The PE stub architecture answers which native launcher starts. The selected MSI Summary Information answers the nested package architecture. Installed executables answer the application architecture. These values may differ.

Classic `AllPlatforms=true` media uses an x86 stub and a WOW64 test. The base MSI is selected on x86 Windows and a `.x64` filename is selected when the process runs under WOW64. An x86 process emulated on ARM64 also follows that branch, so the selected x64 MSI still needs independent architecture validation. Modern fixed-path media can carry an ARM64 MSI without making the outer stub ARM64.

#### Edition attribution

Advanced Installer product pages associate some output features with paid editions, but a generated package normally records the selected feature and media shape without identifying the license that enabled it. The same physical output can also be rebuilt by a later edition or imported project. Dumplings reports media capabilities and leaves commercial edition unset.

### Format history

Advanced Installer release notes describe feature availability and omit many serialized field changes. The catalog groups releases only when fixture bytes establish a shared footer, catalog, configuration, and transform ABI.

| Release boundary | Producer change relevant to media | Parser consequence |
| --- | --- | --- |
| 1.4 | First documented MSI EXE bootstrapper. | Earliest EXE coverage target; ANSI profile. |
| 1.8 | Downloadable prerequisites. | Main package and prerequisite payloads must remain distinct. |
| 3.6 | Online installation, silent options, and MD5 checks. | Web configuration and digest evidence become relevant. |
| 4.4 | LZMA bootstrapper compression. | Main package may be inside a compressed archive. |
| 6.1 | Unified x86/x64 packages. | `AllPlatforms` and architecture-derived paths appear. |
| 6.4 | Native Unicode EXE bootstrapper. | Catalog v0 retains its 20-byte framing but changes names and configuration to Unicode. |
| 8.6 | Whole-installer AES option. | Catalog v1 adds the transform word; encrypted archives require structured detection and remain non-extractable without a password. |
| 15.9 and 18.x | Later bootstrapper and MSIX-era feature growth. | Same validated physical profile can carry additional selector classes. |
| 19.9 | Web installer support with LZMA resources. | Online and compressed evidence can coexist. |
| 21.6 | Current archived builder baseline in winget-pkgs. | Direct MSI builder metadata remains the exact-version source when present. |
| 23.0 | Suite Installer output uses MSI. | Route Suite Installer media to MSI analysis. |
| 23.6 | Mixed platform choices include ARM64-era output. | Validate fixed or selected nested package architecture. |
| 23.9 | Latest builder version listed in the Unicode v1 catalog row. | Controlled MSI/MSIX selection fixture. |
| 24.0, 24.1, 24.2, 24.2.1 | Controlled single embedded-MSI builds. | These fixtures match Unicode v1 with structure 100. They do not extend the descriptor's declared release range. |

#### Catalog profiles

| Profile | Builder range | Character mode | Footer | Catalog | Configuration |
| --- | --- | --- | --- | --- | --- |
| `classic-ansi-v0` | 1.4 through 6.3.x | ANSI | `footer-v1` | `catalog-v0-ansi` | `ini-ansi-v1` |
| `classic-unicode-v0` | 6.4 through 8.5.x | Unicode | `footer-v1` | `catalog-v0-unicode` | `ini-unicode-v1` or detected INI encoding |
| `classic-unicode-v1` | 8.6 through 23.9 | Unicode | `footer-v1` | `catalog-v1-unicode` | `ini-unicode-v1` or detected INI encoding |
| `classic-compatible-v1` | Unknown future release | Validated catalog mode | `footer-v1` | fully consumed v1 catalog | detected INI route |

An explicit builder version in the EXE configuration can select a compatible profile or trigger fallback. Nested MSI Summary Information is separate release evidence and does not select the EXE reader. A complete footer and catalog can identify fallback media even when an unknown transform makes it unsupported.

### Compiler and output

#### Build selection

One project can contain several builds. Each build chooses package type, architecture, resources, compression, prerequisite placement, signing, language, and output path. The same application version may therefore have several EXEs with different physical layouts.

#### Direct MSI

Direct MSI output stores package identity in the Property table and authoring evidence in MSI tables, actions, and Summary Information. `CreatingApp: Advanced Installer 10.3` is exact builder-version evidence. A customized `CreatingApp` value such as an application name is not.

#### Embedded EXE

Single-EXE output appends payload ranges and a file catalog to the native bootstrapper, followed by a self-describing footer. Catalog entries can identify the configuration INI, direct MSI, compressed main archive, cabinets, prerequisites, UI resources, and application-file archives.

#### External resources

An EXE can keep the bootstrapper INI, main MSI archive, application-file archive, and other resources beside the launcher. The footer remains in the EXE and its external-resource table declares each sibling by role and relative name. Static extraction resolves those names beneath the setup directory and must not replace missing external media with a similarly named embedded file.

#### Web media

Web media records `MainAppURL` in configuration. The runtime follows that URL before the embedded main-package branch. The local EXE may still contain prerequisites or UI resources, but they do not establish the downloaded MSI identity.

#### Compressed media

Advanced Installer can place the MSI and installation files in an LZMA-backed 7z archive. The catalog identifies the archive. Its nested paths identify the MSI selected after extraction. Password-protected media uses AES-256 and requires `/aespassword`. During nested-archive inspection, Dumplings reads the 7z coder metadata and reports encrypted entries or an encrypted header, but it does not decrypt password-protected content.

#### Prerequisites

Prerequisites can be embedded, stored beside the EXE, or downloaded. Their own detection rules, command lines, privilege requirements, and result handling are separate from the main MSI. A bootstrapper can therefore require elevation or fail silent installation before the main package starts.

## Binary structure

[Container layouts and record framing](binary-format.md#binary-structure).

## Detection invariants

[Structural detection rules](parser-implementation.md#detection-route).

## Metadata projection

[Field sources and runtime evidence](configuration-and-selection.md#metadata-projection).

## Bounds and malformed input

[Validation and extraction limits](parser-implementation.md#bounds).

## Performance considerations

[Operation reuse and performance notes](parser-implementation.md#performance-considerations).

## Known gaps

[Known gaps and unresolved behavior](parser-implementation.md#limits-and-gaps).

## Implementation mapping

[Plugin files and implementation entry points](parser-implementation.md#implementation-mapping).

## Representative fixtures

[Fixture coverage and regression evidence](parser-implementation.md#coverage).

## Source references

- [Advanced Installer version history](https://www.advancedinstaller.com/version-history.html)
- [Advanced Installer 4.4 release notes](https://www.advancedinstaller.com/release-4.4.html)
- [Advanced Installer 6.4 release notes](https://www.advancedinstaller.com/release-6.4.html)
- [Advanced Installer bootstrapper configuration and AES encryption](https://www.advancedinstaller.com/user-guide/configuration-tab.html)
- [Advanced Installer EXE bootstrapper command line and `/aespassword`](https://www.advancedinstaller.com/user-guide/exe-setup-file.html)

- [Advanced Installer user guide](https://www.advancedinstaller.com/user-guide/)
- [Komac Advanced Installer parser](https://github.com/russellbanks/Komac/tree/main/src/analysis/installers/advanced)
- [SabreTools Advanced Installer structures](https://github.com/SabreTools/SabreTools.Serialization/tree/main/SabreTools.Data.Models/AdvancedInstaller)
