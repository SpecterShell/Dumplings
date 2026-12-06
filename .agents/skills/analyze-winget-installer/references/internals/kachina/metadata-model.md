# Kachina metadata model

See the [family overview](overview.md) for supported formats and source references.

## Metadata projection

### Configuration JSON

Structural detection requires non-empty `appName`, `publisher`, `regName`, and `exeName`. Defaults exist for optional runtime fields.

| Field | Meaning | Parser projection |
| --- | --- | --- |
| `appName` | application and shortcut display name | `DisplayName` |
| `publisher` | ARP publisher | `Publisher` |
| `regName` | uninstall subkey | `ProductCode` |
| `exeName` | main installed executable | display icon and payload analysis target |
| `uninstallName` | generated uninstaller name | uninstall command, default `uninst.exe` |
| `updaterName` | generated updater name | extraction and uninstall file list, default `update.exe` |
| `programFilesPath` | default target below Program Files | `DefaultInstallLocation` |
| `uacStrategy` | target-writability elevation policy | default and supported scope evidence |
| `source` or `dfsPath` | update source or ordered source catalog | source evidence only, never fetched by parser |
| `runtimes` | prerequisite package identifiers | dependency evidence; does not become automatic manifest dependencies |
| `userDataPath` | optionally removed user data | uninstall behavior evidence |
| `ignoreFolderPath` | update-preserved paths | update behavior evidence |
| `extraUninstallPath` | additional removal paths | uninstall behavior evidence |
| `needWebView2` | host runtime requirement | dependency evidence |

Current `source` can be a string or an ordered array containing `id`, `name`, `uri`, `hidden`, and `icon`. The parser retains every valid source and selects the first as default evidence. Entries without a URI produce a field-specific diagnostic.

### Release metadata

| Field | Meaning |
| --- | --- |
| `repo_name` | release repository identity |
| `tag_name` | installed DisplayVersion |
| `hashed` | installed path, size, and content hash records |
| `patches` | old/new hash patch relationships |
| `deletes` | paths removed during update |
| `installer` | metadata about the generated installer itself |

Config-only media omits metadata. Its product identity and target source remain available, but target version, installed payload catalog, architecture, and integrity evidence require the source metadata fetched by the runtime.

### Payload identity

`hashed[].file_name` is the installed relative path. `md5` or `xxh` selects the physical TLV name. `size` is the expected decompressed length. Record-name identity and content integrity are checked independently.

### System effects

The built-in runtime creates Start Menu application and uninstall shortcuts, an optional desktop shortcut, updater and uninstaller executables, and one ARP row after release metadata is available. It preserves or deletes paths from configuration and metadata lists. The current structured configuration does not provide general registry, protocol, file-extension, PATH, autorun, firewall, or certificate operations. Those arrays remain empty unless a future source-backed structure proves them.

### Unknown fields

Unknown JSON properties remain available on `Configuration` and `Metadata`. They do not become manifest fields. Dynamic online source responses and HDiff result state remain outside the static metadata model.

### Setup runtime

#### Startup

The runtime reads embedded configuration, parses command-line arguments, chooses an online source when required, resolves the target directory, checks whether the main executable or ARP metadata indicates an existing installation, and classifies target writability as `Private`, `Writable`, or `Unwritable`. `uacStrategy` converts that state into an elevation decision before file, runtime-package, shortcut, uninstaller, and registry operations.

#### Command line

| Switch | Runtime behavior | WinGet field |
| --- | --- | --- |
| `-S` | non-interactive silent installation | `InstallerSwitches.Silent` |
| `-I` | unattended installation with progress UI | `InstallerSwitches.SilentWithProgress` |
| `-D <path>` | select target directory | `InstallerSwitches.InstallLocation` |
| `-O` | force online source behavior | diagnostic and runtime evidence |
| `-U` | uninstall route | uninstaller evidence |

The parser returns `interactive`, `silent`, and `silentWithProgress` for structurally supported media. Config-only media can use the same host switches, but target version and payload success still depend on online source availability.

#### Source selection and update

The runtime accepts one source URI or an ordered source catalog. A hidden source selector can choose a source ID. Embedded metadata supports offline installation. Config-only media fetches release metadata and payload records. The parser returns source records but does not issue network requests.

During update, metadata hash comparisons decide which files can be retained, downloaded, patched, replaced, or deleted. `ignoreFolderPath` preserves configured directories. Metadata `deletes` removes obsolete paths. HDiff patches are recorded as potential routes, but the parser extracts complete embedded payload files only.

#### Prerequisites

The `runtimes` array can request .NET or Visual C++ runtime packages. A package can embed matching installers as raw appended TLVs or download them. The runtime executes those prerequisites before finishing application setup. The parser reports configured and embedded packages separately and never copies them automatically into WinGet `Dependencies`.

#### Finalization

After payload deployment the runtime creates the installed updater and uninstaller from its own executable prefix, creates shortcuts, and writes ARP state when release metadata is available. Silent mode closes the host after completion. Application launch policy and first-run effects belong to the target application and require runtime evidence.

#### Scope and elevation variants

The default Program Files route is machine scope and self-elevates. For `prefer-admin` or `prefer-user`, `-D` can select a private user directory and keep the process unelevated, causing HKCU ARP registration. The same artifact therefore supports complete machine and user variants. A user variant must include both the user scope and its custom install-location choice; merely setting `Scope: user` does not change the runtime target.

#### Exit and failure behavior

Malformed index, hash, decompression, source, prerequisite, and filesystem errors can terminate installation before ARP finalization. The parser does not claim nonstandard success codes without source and VM evidence for the exact generation. Config-only source failures and prerequisite installers remain external failure domains.

### Uninstaller and ARP

#### Built-in ARP record

After release metadata is available, Kachina writes one uninstall key named by `regName`:

```text
Software\Microsoft\Windows\CurrentVersion\Uninstall\<regName>
```

The hive follows actual process elevation. An elevated install writes HKLM. An unelevated private-path install writes HKCU. Registry view follows the host architecture for the generated runtime.

| Value | Source |
| --- | --- |
| `DisplayName` | configuration `appName` |
| `DisplayVersion` | metadata `tag_name`, with runtime fallback only outside static evidence |
| `Publisher` | configuration `publisher` |
| `InstallLocation` | selected target directory |
| `DisplayIcon` | target plus `exeName` |
| `UninstallString` | target plus `uninstallName` |
| `EstimatedSize` | sum of metadata installed-file sizes divided by 1024 |
| `NoModify` | 1 |
| `NoRepair` | 1 |
| `InstallerMeta` | serialized release metadata used by update and uninstall |

The default parser projection uses `%ProgramFiles%\<programFilesPath>` and the machine route. `RegistryRoutes` records the conditional HKCU alternative. `AppsAndFeaturesEntries` describes the default route and should be compacted by WinGet manifest optimization when ProductCode, display name, publisher, or installer type are redundant.

#### Generated uninstaller

The uninstaller is reconstructed from the installer PE prefix, configuration record, and optional image. Its pre-index fields are cleared. At runtime it reads `InstallerMeta`, removes metadata payload files, updater, configured extra paths, optional user-data paths, shortcuts, the uninstall registry key, and itself.

`extraUninstallPath` is always part of the configured cleanup set. `userDataPath` is removed only when the user selects that option. Paths can contain `${INSTALL_PATH}` and `${APP_NAME}` substitutions. Static parsing retains these templates and their deterministic configuration values.

#### Updates

An update can locate an existing installation by the current directory, parent directory, then HKLM and HKCU ARP `InstallLocation`. If installation state came from a registry route, finalization can recreate the updater, uninstaller, and ARP metadata. Static identity remains `regName` across versions.

#### Visibility and matching

Kachina's built-in record is visible and has no `SystemComponent` flag in the verified source. The ProductCode must not be replaced by a payload hash, application executable name, source ID, or repository name. User and machine installations use the same key name in different hives, so scope is part of the installed-state match.
