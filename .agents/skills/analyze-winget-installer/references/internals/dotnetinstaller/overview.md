# dotNetInstaller internals

This reference describes the dotNetInstaller file format and runtime behavior consumed by Dumplings. Use the [dotNetInstaller workflow](../../families/dotnetinstaller/workflow.md) for package analysis and WinGet authoring.

Read [binary notation](../../parser-development/binary-notation.md), [parser contracts](../../parser-development/contracts.md), and [performance guidance](../../parser-development/performance.md) before changing the parser.

## Supported formats and variants

### Structural routes

| Route | Resource organization | Parser consequence |
| --- | --- | --- |
| `ConfigurationOnly` | configuration XML without `RES_CAB` | Payloads are downloaded, adjacent, or absent, so explicit companion files are required for nested parsing. |
| `GlobalCabinetExtensionless` | `SETUP_1`, `SETUP_2`, ... | One historical cabinet set is available to all components. |
| `GlobalCabinetNamed` | `SETUP_1.CAB`, `SETUP_2.CAB`, ... | One modern named cabinet set is available to all components. |
| `PerComponentCabinetsExtensionless` | global parts plus `SETUP_<ID>_<N>` | Transitional per-component ownership without `.CAB` resource suffixes. |
| `PerComponentCabinetsNamed` | global parts plus `SETUP_<ID>_<N>.CAB` | Current component-owned cabinet route. |
| `MixedCabinetNames` | named and extensionless parts coexist | Structurally valid custom or transitional media. Each logical set is validated independently. |

### Architecture

#### Producer and runtime

The managed InstallerLinker takes the native or HTML launcher, writes application version resources, embeds configuration XML, and stores payload cabinets as PE resources. The resulting file still executes the native dotNetInstaller runtime. Application `FileVersion` and `ProductVersion` therefore identify the packaged product and cannot identify the builder runtime by themselves.

The native runtime reads command-line state, loads the primary configuration, follows reference configurations, selects applicable install configurations, and runs each selected component. It owns orchestration, logging, reboot policy, and UI. Component installers own most installed files and usually own ARP registration.

#### Evidence layers

| Layer | Static evidence | Runtime-dependent evidence |
| --- | --- | --- |
| PE runtime | launcher kind, requested execution level, compiled option tokens, exact schema token | current process elevation and relaunch outcome |
| Configuration graph | component types, filters, commands, downloads, references, controls, installed checks | selected optional components and machine-state conditions |
| Cabinet and sidecars | physical file paths, bytes, nested MSI databases | unavailable downloads and external files not supplied by the caller |
| Nested installer | ProductCode, UpgradeCode, MSI scope, builder, ARP visibility | custom actions and target-machine conditions |
| Completion phase | authored commands and mode fallback | arbitrary executable side effects and application launch behavior |

#### Identity domains

Keep the outer application version, configuration schema, configuration and component IDs, nested ProductCode and UpgradeCode, and retrieval URLs separate. The outer PE version belongs to the packaged application. A nested ProductCode identifies one installed MSI product. Download URLs identify inputs and do not establish installed identity.

`RuntimeVersion` is authoritative only when `schema.version` agrees with an exact null-terminated token in non-resource PE data. This check avoids treating application version resources as runtime evidence.

#### Configuration and component selection

The root can contain several install configurations and reference configurations. Locale, OS, processor architecture, and authored selection attributes narrow the graph. Required components can still have state-dependent installed checks. Optional controls can change selection interactively. Static analysis returns every route plus filter evidence. It does not choose a route from the analysis host's locale or architecture.

Reference configurations are separate documents loaded to a maximum depth of ten. The parser accepts only caller-supplied trusted copies, resolves the authored filename deterministically, detects cycles, and preserves document provenance.

#### Payload namespaces

Global cabinet entries are visible to every component. A component cabinet is visible only to the normalized component ID that owns it. `#CABPATH` resolves within these embedded namespaces. `#TEMPPATH`, `#APPPATH`, and `#STARTPATH` refer to runtime files outside the cabinet namespace and require explicit companion evidence.

#### Trust boundary

Configuration XML and cabinets are untrusted binary input. Parsing may decode XML, enumerate cabinets, inspect nested MSI databases, and calculate deterministic command routes. It must not download a component, invoke a nested executable, evaluate target registry or WMI state, or run completion commands on the host.

### Format history

The upstream history separates physical storage changes from command-line behavior. A current-looking cabinet layout does not prove every current switch, and an old layout can be linked with later runtime capabilities.

| Boundary | Source-backed change | Parser behavior |
| --- | --- | --- |
| Early 1.x | `/q`, configuration XML, and one global cabinet set | `LegacyQuiet` can prove only the outer quiet switch; nested unattended behavior remains route-specific. |
| 2009-02-22 | ordered mixed XML children replace plural grouping nodes | Both grouped historical elements and current ordered elements are parsed. |
| 2009-04-25 | `/qb` and basic UI mode | `BasicUI` can expose `silentWithProgress` only when the token exists in the runtime. |
| 2009-10-29 | custom splash resources and `/nosplash` | Splash presence and switch capability are evaluated independently. |
| 2009-12-01 | files move into component-owned cabinet sets | Resource names can encode normalized component IDs. |
| 2009-12-09 | cabinet resource names gain `.CAB` | Named and extensionless cabinet profiles remain distinct. |
| 2010-07 | native and HTML launchers share the configuration model | HTM resources identify `LauncherKind: Html` without changing command semantics. |
| 2010-08-26 | `/noreboot` and revised reboot result handling | `RebootControl` can add `/noreboot`; earlier profiles cannot. |

#### Verified release families

| Fixture family | Observed route | Capability evidence |
| --- | --- | --- |
| Historical 2007/2008 launchers | `ConfigurationOnly` | quiet-only runtime; no packaged component identity |
| Official 2.3 samples | `PerComponentCabinetsNamed` | `/q`, `/qb`, `/nosplash`, `/noreboot`, logging, and mode-specific component commands |
| Official 3.2.115 samples | `PerComponentCabinetsNamed` | stable current XML and cabinet behavior |
| CodeMeter Runtime 9.10 | `GlobalCabinetNamed` | current outer switches, one repeated WiX MSI, and authored nested commands that do not prove unattended modes |

The parser does not infer an exact release from cabinet names. `FormatGeneration` describes resource organization, `RuntimeCapabilityProfile` describes compiled switches, and `RuntimeVersion` requires the schema/token agreement described in [Architecture](#architecture).

Historical attribute aliases remain valid. Current values take precedence over aliases when both exist. Unknown future XML attributes remain on raw attribute maps. Unknown component types remain structured evidence and cannot be promoted to an unattended route.

Mixed cabinet naming is accepted only when every set has valid part numbering and cabinet continuation metadata. This is a compatibility route and does not guess a release.

## Binary structure

[Container layouts and record framing](binary-format.md#binary-structure).

## Detection invariants

[Structural detection rules](parser-implementation.md#detection).

## Metadata projection

[Field sources and runtime evidence](metadata-model.md#metadata-projection).

## Bounds and malformed input

[Validation and extraction limits](parser-implementation.md#bounds).

## Performance considerations

[Operation reuse and performance notes](parser-implementation.md#performance-considerations).

## Known gaps

[Known gaps and unresolved behavior](parser-implementation.md#limits-and-gaps).

## Implementation mapping

[Plugin files and implementation entry points](parser-implementation.md#dotnetinstaller-parser-implementation).

## Representative fixtures

[Fixture coverage and regression evidence](parser-implementation.md#coverage).

## Source references

- [dotNetInstaller repository](https://github.com/dotnetinstaller/dotnetinstaller)
- [InstallerLinker resource writer](https://github.com/dotnetinstaller/dotnetinstaller/blob/master/InstallerLib/InstallerLinker.cs)
- [Configuration loader](https://github.com/dotnetinstaller/dotnetinstaller/blob/master/dotNetInstaller/ConfigFileManager.cpp)
- [Component extraction](https://github.com/dotnetinstaller/dotnetinstaller/blob/master/dotNetInstallerLib/ExtractComponent.cpp)
- [UI mode fallback](https://github.com/dotnetinstaller/dotnetinstaller/blob/master/dotNetInstallerLib/InstallUILevel.cpp)
- [Command-line parser](https://github.com/dotnetinstaller/dotnetinstaller/blob/master/dotNetInstallerLib/InstallerCommandLineInfo.cpp)
