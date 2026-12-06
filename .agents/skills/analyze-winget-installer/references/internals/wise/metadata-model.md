# Wise metadata model

See the [family overview](overview.md) for supported formats and source references.

## Binary structure

### Payload catalog

Every projected `InstallFile` state becomes one `PayloadCatalog` entry. `DeflateStart` and `DeflateEnd` are relative to the payload-data base selected by the Wise overlay header. `ResolvedDestinationPath` means that known project variables were substituted. It may still contain runtime variables and therefore is not necessarily a usable host path.

Several records can target the same path because Wise projects can install language-specific or condition-specific alternatives. The catalog preserves decoded records in source order. The public extractor does not export this catalog as an installed-file tree or use collision handling to choose among conditional alternatives.

### Nested payload authority

For a WiseScript package, Dumplings examines at most 16 file records whose destination ends in `.exe`. Each candidate is decompressed and checked as a PE. A nested executable becomes MSI authority only when it contains a bounded `.WISE` record with a valid MSI CFB root CLSID and matching CRC32. Filename, PE description, and CFB magic alone are insufficient.

When this route succeeds, `EmbeddedMsiPayloadRecord` identifies the exact WiseScript file action, `EmbeddedMsi` identifies the exact MSI byte range inside that payload, and MSI tables supply the returned product metadata. The outer WiseScript remains authoritative for wrapper installability and elevation behavior.

## Metadata projection

### Evidence layers

Wise metadata can originate in the outer PE or NE host, an embedded WSE source listing, compiled WiseScript state records, a nested Wise launcher, or a nested MSI database. These layers describe different objects. The parser keeps them separate and chooses the narrowest authoritative source for each returned field.

| Output | Preferred evidence | Safe fallback |
| --- | --- | --- |
| `DisplayName` | nested MSI `ProductName` | WSE `Title` |
| `DisplayVersion` | nested MSI `ProductVersion` | WSE `Version` |
| `Publisher` | nested MSI `Manufacturer` | outer PE `CompanyName` |
| `ProductCode` | nested MSI `ProductCode` | none; a custom WiseScript uninstall suffix is candidate evidence until its branch is proven |
| `UpgradeCode` | nested MSI `UpgradeCode` | none |
| `Scope` | explicit nested MSI scope evidence | none; requested elevation does not by itself prove the ARP hive |
| `DefaultInstallLocation` | nested MSI directory resolution | none |
| `Protocols` and `FileExtensions` | nested MSI registry and extension tables | none; unexecuted WiseScript associations remain evidence only |

### WSE source member

Some Wise 9 media contains an `INSTALL_SCRIPT` Deflate member whose decompressed text begins with `Document Type: WSE`. The parser reads only the `item: Global` block and its literal `name=value` properties. It currently uses `Version`, `Title`, `Requested Execution Level`, and numbered variable definitions. It does not interpret arbitrary WSE statements as a source program.

Variable declarations use paired keys such as `Variable Name1` and `Variable Default1`. Dumplings stores these in a case-insensitive dictionary. A missing default is represented as an empty string and is never guessed from a runtime environment.

### Compiled state model

The decompressed `WiseScript.bin` member contains a header and an ordered state sequence. Dumplings projects four state families that affect package analysis:

| State | Evidence returned |
| --- | --- |
| `InstallFile` | payload offsets, compressed and inflated sizes, CRC32, and destination expression |
| `EditRegistry` | root and flags, data type, key, value name, and value expression |
| `ExecuteProgram` | executable path, arguments, working directory, and flags |
| `CallDllFunction` | deterministic variable assignments for compiler-generated `f16` records; other DLL calls remain opaque |

The parser also returns operation counts so an analyst can see which unprojected state families exist. A state record proves that an operation is compiled into the package. It does not prove that surrounding conditionals select the operation during a particular installation.

### Variable substitution

`Resolve-WiseVariableText` performs bounded, case-insensitive replacement of `%NAME%` references using only literal variables recovered from WSE metadata or deterministic compiler-generated assignment records. Resolution stops after 16 passes. Unknown references remain visible in the returned expression. Self-referential values are not expanded recursively.

Known runtime variables such as `%MAINDIR%`, `%TEMP%`, `%WORKINGDIR%`, and `%SYSTEM%` are not assigned host values during static parsing. Replacing them with paths from the analysis computer would fabricate installation behavior.

### Setup runtime

#### Execution routes

The selected structural route determines which runtime interprets the command line and which component writes installed state.

| Route | First runtime | Installed-state owner |
| --- | --- | --- |
| `WiseSection/Msi` | Wise for Windows Installer launcher | nested MSI and Windows Installer |
| `WiseScript/Overlay` | WiseScript runtime | WiseScript, or a payload it executes |
| `ResourceLauncher/WiseScript` | vendor launcher, then WiseScript runtime | WiseScript or its selected nested payload |
| `NewExecutable/WiseScript` | 16-bit NE Wise runtime | WiseScript |

Do not apply MSI switches merely because a WiseScript package eventually launches an MSI. The outer process can consume, ignore, or forward the command line before the MSI starts.

#### Silent installation

For WiseScript without selected MSI metadata, the parser returns `/S` in both unattended switch slots. That includes legacy overlays whose script model is unresolved. These are parser suggestions; they do not prove unattended behavior for the artifact.

For the direct `WiseSection/Msi` route the parser suggests `/quiet /norestart`, `/passive /norestart`, and an MSI-style log argument. It includes an install-location argument only when the embedded MSI identifies its property. Validate actual argument handling for the selected launcher.

The NavigatorPlus 1.42 x86 and x64 fixtures exercise a WiseScript prerequisite wrapper with a nested Wise MSI launcher. When the parser recovers MSI metadata through WiseScript, it returns only `interactive`, an empty switch map, and `Wise.Installability.NestedMsiInteractiveOnly`. That policy avoids assuming switch forwarding for other wrappers.

#### Elevation

An embedded WSE `Requested Execution Level=requireAdministrator` is strong evidence for `ElevationRequirement: elevationRequired`. It does not prove `Scope: machine`. A nested MSI can still omit an explicit `ALLUSERS=1` contract or choose scope dynamically.

For MSI-owned routes, explicit MSI properties and table evidence determine scope. When the MSI does not prove one scope, the parser leaves `Scope` unresolved even if the wrapper requests elevation. VM validation must then observe the real ARP hive and registry view.

#### Architecture

The launcher machine type is bootstrapper architecture. Installed architecture comes from the nested MSI template and, when necessary, extracted application binaries. A 32-bit Wise launcher can install a 64-bit MSI or mixed payload. The parser keeps the outer PE version information separately and returns nested MSI architecture evidence under the common fields.

#### Nested execution and external calls

`ExecuteProgram` records expose the configured path and arguments but are not executed. A nested executable is not assumed to own ARP merely because the script launches it. Dumplings requires structural MSI evidence or VM installed-state evidence.

Non-compiler-generated `CallDllFunction` records produce `Wise.Metadata.ExternalDllEffectsOpaque`. Their exported functions can change files, registry state, services, or installation decisions in ways that the static state projection cannot observe.

#### Exit codes

The parser does not fabricate `InstallerSuccessCodes`. WiseScript wrapper exit-code propagation varies by route and nested process. Capture the process exit code during VM validation, including cancellation and successful silent installation where supported.

### Uninstaller and ARP

#### Two ownership models

Wise packages can write a custom uninstall row through WiseScript registry actions or delegate registration to Windows Installer. The parser reports these models separately.

For `WiseSection/Msi` and structurally validated nested-MSI routes, MSI `ProductCode`, `UpgradeCode`, product properties, and Windows Installer ARP behavior are authoritative. The visible entry normally has `InstallerType: msi` even though WinGet downloads an EXE wrapper.

For pure WiseScript media, the script can write values below `Software\Microsoft\Windows\CurrentVersion\Uninstall`. The suffix of that literal key is a candidate EXE ProductCode. The parser returns such rows in `AppsAndFeaturesEvidence` but does not promote them to `ProductCode` or `AppsAndFeaturesEntries` until control-flow or VM evidence proves that the row is written.

#### Registry root decoding

The low five bits of a projected Wise registry root field select the hive. Dumplings currently recognizes `1` as HKCU and `2` as HKLM for uninstall evidence. Records with the deletion flag `0x40` are excluded. Other roots are preserved in the general `RegistryWrites` evidence but cannot own a conventional WinGet ARP row.

The parser groups literal values by root and key. It projects `DisplayName`, `DisplayVersion`, `Publisher`, `InstallLocation`, `UninstallString`, `QuietUninstallString`, `DisplayIcon`, and `SystemComponent` without normalizing their text. Unknown values remain in the row's `Values` dictionary.

#### Visibility

An uninstall key can be hidden by `SystemComponent=1`, omitted by a condition, overwritten by another state, or removed during rollback. Static presence of registry states does not establish a visible final row. MSI metadata is stronger because Windows Installer owns registration through the validated product database, although custom actions can still alter visibility and require VM validation.

#### ProductCode rules

Use the MSI ProductCode for MSI-owned registration. Do not use a Wise temporary Run key, resume token, log filename, generated uninstaller path, or launcher identifier as ProductCode.

For custom WiseScript rows, use the exact literal uninstall-key suffix only after the active path is proven. If multiple literal keys exist, return all candidates and leave the scalar ProductCode unresolved. If exactly one exists but branch conditions are not interpreted, retain it as candidate evidence and emit `Wise.Metadata.ScriptArpConditionsRequireValidation`.

#### VM comparison

Follow the shared installed-state workflow and compare at least HKLM 64-bit, HKLM 32-bit, and HKCU. Record `WindowsInstaller`, `SystemComponent`, uninstall commands, install location, display icon, and value kinds. Compare the observed row to the exact parser tuple. A matching display name alone is not sufficient.

### Evidence vocabulary

| Evidence | Establishes | Does not establish |
| --- | --- | --- |
| Valid NE or PE structure plus a bounded Wise overlay header | WiseScript container route | Product identity or active script branches |
| Raw-Deflate member with matching trailer CRC32 | Physical member boundary and content integrity | Runtime execution of that member |
| Decoded WiseScript state record | A compiled operation and its operands | Whether a conditional branch runs on the target machine |
| Literal uninstall-key action | Candidate ARP identity and values | Visibility without condition and VM evidence |
| Valid `.WISE` MSI record with MSI root CLSID and CRC32 | Exact nested MSI bytes | Outer-wrapper switch forwarding |
| Parsed MSI tables | MSI ProductCode, UpgradeCode, package architecture, associations, and explicit scope | Behavior added or suppressed by the outer WiseScript runtime |
| VM installed-state comparison | Active ARP row, installed files, scope, and switch behavior for that fixture | A rule for unrelated Wise generations |
