# DeployMaster metadata model

See the [family overview](overview.md) for supported formats and source references.

## Metadata projection

### Identity

The locator identity is form-feed-delimited strict UTF-8. Fields 0 through 6 contain publisher, publisher URL, display name, package URL, display version, OLE Automation release day, and copyright. Fields 7 through 10 contain readme filename, license filename with an optional leading policy marker, and x86/x64 support-DLL filenames. Fields 11 through 18 contain machine and user application paths, common-files and publisher-common paths, machine and user menu paths, and common and user data paths.

The first byte of locator field 11 is a route marker: `0x01` means machine, `0x02` means user, `0x03` means dual scope, and `0x06` means user scope with required administration. The byte is removed before path projection. Raw and normalized paths are retained separately.

Classic identity is Windows-1252 and uses a different 17-field schema. It adds a display-icon filename at field 7 and has only one support-DLL field. Its installation and menu paths occupy fields 11 through 14. Classic and locator identities must never share positional decoding.

### Components

Locator component metadata begins with a byte count. Each record contains a length-prefixed UTF-8 name, flags, requirement indexes, and a description. Flag bit `0x02` selects default installation and bit `0x01` makes the component user-selectable. Requirement indexes must point to earlier components and cannot repeat.

Classic components use byte-length Windows-1252 strings and a related flag layout. The parser reports stable component indexes because installation forests and item groups are serialized in component order.

### Installation tree

Locator installation trees are recursive. A marker below `0xFE` introduces a UTF-16LE directory name and create-empty flag. `0xFE` starts an item list and `0xFF` closes the current list. File items preserve component, source index, destination, x86/x64 applicability, overwrite policy, uninstall retention, and optional arguments. Shortcut and URL-shortcut records preserve their target, destination, labels, flags, and arguments.

Classic forests use byte-length Windows-1252 directory names but the same `0xFE` and `0xFF` structural roles. The implemented route recovers `%APPFOLDER%`, `%APPMENU%`, `%DESKTOP%`, and nested destinations without assigning names from payload order.

### Registry program

Locator registry metadata is a recursive opcode stream. Implemented opcodes select roots and child keys, delete keys, choose default or named values, keep existing values, configure logging/removal, write `REG_SZ`, `REG_DWORD`, or `REG_BINARY`, and terminate branches. `HKEY_AUTO` maps to HKCU, HKLM, or conditional SHCTX according to the selected installation scope.

Classic registry records use a NUL-terminated root and a smaller branch vocabulary. Both routes return typed `CustomRegistryWrites` and `DeletedRegistryKeys`. They do not apply writes to the analysis host.

Literal writes under `Software\Microsoft\Windows\CurrentVersion\Uninstall` are grouped into custom ARP candidates. Entries without `DisplayName` or with nonzero `SystemComponent` remain registry evidence but are excluded from visible `AppsAndFeaturesEntries`.

### Associations

Dedicated file-type records preserve extension, description, default-selection evidence when present, icon indexes, action names, architecture-specific executable indexes, and parameters. An executable index of `-1` is unresolved and cannot establish an installed command. Literal class registrations from the Registry tab are interpreted independently and merged with the dedicated records.

### Prerequisites and execution

Locator trailing metadata contains a built-in .NET Framework requirement and custom prerequisite descriptors. The .NET record exposes compatible 1.0 through 3.5 flags, the minimum supported 4.x release, optional bundled installer filename, and fallback URL. Undocumented trailing bytes stay raw.

Completion and uninstall records hold architecture-specific file indexes and arguments. Resolved indexes become `ExecutedPayloads` with `AfterInstall` or `BeforeUninstall` stages. The parser reports the child file and command but does not infer its side effects or silent behavior.

Classic prerequisite and completion records remain unresolved. Their bounded positions are preserved, and the parser emits `DeployMaster.Metadata.ClassicEffectsPartial` without treating absent projections as proof of absent behavior.

### Policy records

`UpdatePolicy` reports deletion of obsolete files, compatible-release requirements, patch text, and blocked window classes or captions. `CompletionActions` reports final-message, reboot-prompt, Start Menu display, and post-install launch settings. `UninstallConfiguration` reports pre-uninstall executions and retention behavior.

`PackageSettings` exists on Header74 media. It exposes identity prompts, `PortableInstallationMode`, removable-drive marker policy, allowed-drive policy, and a default portable folder. The common record is three bytes; portable-only fields follow only when the mode is nonzero.

### Setup runtime

#### Scope and elevation

The package-control scope byte is an initial route, while the identity marker establishes the concrete built-in registry and destination behavior. Marker `0x06` is intentionally user scope with required administration even though its package-control value also appears on machine media. The parser reports that route as `Scope=user`, `RegistryRoot=HKCU`, and `RequiresAdministrativeRights=true`.

Dual-scope media chooses user scope when run unelevated on a clean system and machine scope when elevated. A prior machine installation can make a later silent run take the elevated maintenance route. Machine-only media run unelevated with `/silent` exits successfully without installing and without prompting for UAC. These behaviors make launch context part of the evidence. A manifest must not guess one scope from the outer requested-execution level alone.

The runtime can elevate itself. `RequiresAdministrativeRights` describes compiled package behavior and is not automatically equivalent to a WinGet `ElevationRequirement` value.

#### Architecture selection

The normalized control header exposes five practical application modes: x86 only on x86 Windows, x86 on x86 and x64 Windows, mixed x86/x64 selected by the operating system, x64 with an x86 setup stub, and x64 with a pure x64 stub. Per-file flags further select architecture-specific installed items.

Mixed media stores distinct runtime cores, support DLLs, and uninstaller payloads. The installed x86 uninstaller is named `UnDeploy.exe` even when its source record is `UnDeploy32.exe`. The x64 route installs `UnDeploy64.exe`. The outer setup PE machine must not replace this package evidence.

#### Command line

Locator-based runtimes support `/s` and `/silent`, `/nodesktop`, `/temp`, `/appfolder`, `/appcommonfolder`, `/appmenu`, and `/userdata`. Mixed media can accept `/32`. Verified dual-scope Header70 and Header74 media supports `/userall`. Header66 does not.

Header70 and Header74 runtime cores contain `/noadmin`, which suppresses the elevated relaunch and the DeployIT `Stub` registration path. Header66 uses an older `/elevate /silent` relaunch protocol. `/components`, `/advanced`, `/usercurrent`, `/userall`, and `/elevate` also occur as internal mode markers. Token presence alone does not prove that an internal marker is a supported public override. `/usercurrent` remains withheld until direct invocation behavior is independently validated.

`/portable` is reported only when package settings enable a portable route and the bounded runtime core contains the exact token. Generated PE versions identify the packaged application, so a reported application version cannot be compared with the DeployMaster 7.5 feature introduction.

Classic 2.5.x runtime images contain no referenced unattended switch table or bounded slash-token route. They are interactive-only. Family-level modern suggestions must be replaced by exact parser evidence for a classic artifact.

#### Portable routes

`PortableInstallationMode=Never` has no portable path. `UserChoice` preserves normal installation and allows a separate portable choice. `Always` executes only the portable path and suppresses built-in ARP, registry, shortcut, association, prerequisite, and elevation effects. The parser therefore returns no ProductCode or Apps & Features entry for always-portable media.

The portable switch is not sufficient to classify the setup itself as a WinGet portable installer. The intended invocation, selected destination, and absence of system effects must be validated for the package being authored.

#### Prerequisites and child execution

Silent DeployMaster does not make a nested prerequisite silent. Built-in .NET and custom prerequisite records are separate installability evidence, and each child command must be analyzed independently. Support DLLs can veto installation, add folders, validate registration input, alter registry behavior, and perform completion work beyond the declarative records.

Post-install and pre-uninstall file indexes are resolved into `ExecutedPayloads`. Their payload architecture and command line are available for follow-up analysis. The parser does not execute them.

#### Expiration and platform policy

The control header contains supported Windows flags, optional Windows 10 and 11 version-code ranges, and a future-Windows bit. These values describe runtime compatibility but do not map mechanically to WinGet `MinimumOSVersion`.

Both fixed-date and days-after-release builder settings compile to one final expiration date and message. The original authoring mode is unrecoverable. An expired artifact can refuse before showing its welcome page, so a time-limited setup should not be submitted when a durable release exists.

#### Uninstaller behavior

The generated uninstaller accepts `/silent` and replays the deployment log. Controlled 6.x uninstallers removed deployed files but left the ARP key stale. Uninstall validation must therefore compare registry state as well as process exit and filesystem changes.

### Uninstaller and ARP

#### Built-in identity

Locator-based normal installations use the compiled `DisplayName` as the uninstall-key leaf and therefore as parser `ProductCode`:

```text
HKCU or HKLM\Software\Microsoft\Windows\CurrentVersion\Uninstall\<DisplayName>
```

The selected scope chooses HKCU or HKLM. Application architecture chooses the 32-bit or 64-bit registry view. Mixed media produces one conditional registration variant per supported scope and application architecture. Filename equality is not sufficient to merge them.

Portable-only media does not execute this built-in route. User-choice portable media retains the normal registration variants because an ordinary installation remains possible.

#### Locator value set

Runtime decompilation and controlled installations establish these built-in values: `DisplayName`, `UninstallString`, `NoModify=1`, `NoRepair=1`, `InstallLocation`, `DisplayVersion`, string `VersionMajor`, string `VersionMinor`, `Publisher`, `HelpLink`, `URLInfoUpdate`, `URLInfoAbout`, optional `DisplayIcon`, computed `EstimatedSize`, and runtime `InstallDate`.

`VersionMajor` and `VersionMinor` are the first two dot-separated display-version components without numeric normalization. `DEMO 6.1.2` therefore becomes `DEMO 6` and `1`. The application URL supplies `HelpLink` and `URLInfoUpdate`. When it is empty, locator runtimes fall back to the publisher URL. `URLInfoAbout` uses the publisher URL.

`EstimatedSize`, `InstallDate`, and the setup-source `Stub` value depend on runtime state and are named but not guessed. An authored application icon can produce `DisplayIcon`, but its final runtime value is not yet decoded and is omitted without fabrication.

#### Uninstall command routes

The installed x86 uninstaller is `UnDeploy.exe`. x64 uses `UnDeploy64.exe`. Mixed media can store `UnDeploy32.exe` and rename it to `UnDeploy.exe` when selected.

Header66 and Header70 always leave the executable path unquoted and quote the log path:

```text
<InstallLocation>\UnDeploy.exe "<InstallLocation>\Deploy.log"
```

Header74 quotes each path only if that path contains a space. Standard Program Files and Local AppData destinations therefore produce:

```text
"<InstallLocation>\UnDeploy.exe" "<InstallLocation>\Deploy.log"
```

A space-free custom destination remains unquoted. This distinction comes from runtime control flow and live registry comparison (not from preferred command-line style).

#### Deployment tracking

The runtime writes the deployment-log path to a value named `<DisplayName>` under `Software\JGsoft\DeployIT` in the same hive and registry view as the built-in uninstall key. The adjacent `Stub` value records the setup source path at runtime. If the previous log remains, a reinstall can choose `Deploy2.log`, `Deploy3.log`, or another indexed name. Static output reports the base path and identifies the runtime-generated name.

#### Classic 2.5 registration

Controlled 2.5.3 installation establishes a 32-bit HKLM key whose leaf and ProductCode are the classic package `DisplayName`. The visible `DisplayName` concatenates publisher, package name, and version. The classic route writes only `DisplayName` and `UninstallString` to ARP. It does not write Publisher, DisplayVersion, InstallLocation, NoModify, NoRepair, EstimatedSize, or InstallDate.

```text
%WINDOWS%\UnDeploy.exe "<MachineInstallLocation>\Deploy.log"
```

The classic uninstaller is shared under `%WINDOWS%`, while the package log remains in the application folder. The same `Software\JGsoft\DeployIT` tracking convention records the log. Installed-state claims for 2.5.4 and 2.5.5 remain limited to the structurally common fields until those artifacts are validated live.

#### Explicit Registry-tab ARP rows

DeployMaster does not expose a built-in hidden-ARP option. Explicit Registry-tab writes can create additional uninstall keys, override the built-in row when the key leaf matches, or create hidden records with `SystemComponent=1`. The parser groups literal unconditional values, excludes hidden rows from `AppsAndFeaturesEntries`, and preserves every raw write.

Controlled projects establish a visible HKLM custom row, a hidden HKLM row, and a user project that writes a visible HKCU custom row plus a hidden HKLM row while elevated. The builder enforces corresponding hive constraints. A custom ProductCode is a second package identity unless its uninstall-key leaf matches the built-in display-name key.

#### Validation consequences

Compare `BuiltInRegistrationVariants` with the actual launch scope and architecture. Confirm `UninstallString`, registry view, log path, custom rows, hidden-row visibility, and stale-key behavior after silent uninstall. Do not add optional ARP values that static structures cannot establish.

### Scope, variables, and runtime selection

The identity marker is authoritative when it distinguishes machine, user, dual-scope, or current-user-with-administration behavior. The package-control scope byte is a consistency check and can intentionally differ for marker `0x06`. `HKEY_AUTO` and scope-dependent paths remain conditional for dual-scope media until the launch context selects a route.

DeployMaster paths use installer variables (never literal host paths). The parser converts stable roots such as `%PROGRAMFILES%`, `%LOCALAPPDATAROOT%`, `%APPDATAROOT%`, and `%COMMONAPPDATAROOT%` to manifest-safe environment paths while preserving raw values beside the resolved form. `%APPFOLDER%`, menu, common-data, and user-data destinations depend on the selected scope and the authored identity fields. Unknown variables remain unresolved and are never expanded against the analyst's machine.

The runtime chooses x86, x64, or mixed payloads from the normalized core table and per-install-item applicability flags. Mixed media can contain identically named architecture-specific support DLLs and uninstallers as distinct physical entries. File identity therefore includes catalog position and architecture applicability. Filename alone is not a unique key.

### Registry and associations

The registry block is a recursive opcode stream. An outer `0x01` introduces a root name and branch. A non-`0x01` byte ends the root list. Branch opcodes are `0x01` child key, `0x02` delete key during uninstall, `0x03` select default value, `0x04` select named value, `0x05` keep an existing value, `0x06` logging/removal behavior, `0x07` `REG_SZ`, `0x08` `REG_DWORD`, `0x09` `REG_BINARY`, and `0xFF` end branch. `HKEY_AUTO` resolves to HKCU for user scope, HKLM for machine scope, and SHCTX for dual-scope media.

The following file-association block has two validated string-framing routes. Current 7.7 records use length-prefixed UTF-8 strings and include a default-selection byte. Archived 6.0 through 7.2 records use form-feed-terminated Windows-1252 strings and omit that byte. Header74 media selects between them from the first bounded record field (the header size alone is insufficient). Both routes store literal extensions, descriptions, architecture-specific icon indexes, and action records. An action holds its name, x86/x64 executable indexes, and parameters. Registry-tab class writes are interpreted separately and then merged with these dedicated records.

For a normal installation, the runtime derives the uninstall key as `Software\Microsoft\Windows\CurrentVersion\Uninstall\<DisplayName>` in HKCU or HKLM according to the selected scope and architecture-selected registry view. Runtime decompiles of the 6.0.1, 6.5.1, 7.6.0, and 7.7.0 cores confirm the complete built-in value set: `DisplayName`, `UninstallString`, `NoModify` and `NoRepair` as DWORD 1, `EstimatedSize` as a computed DWORD, `InstallDate` as a `yyyymmdd` string, `InstallLocation`, `DisplayVersion`, string `VersionMajor` and `VersionMinor`, `Publisher`, `HelpLink`, `URLInfoUpdate`, `URLInfoAbout`, and `DisplayIcon`. `VersionMajor` and `VersionMinor` hold the first two dot-separated `DisplayVersion` components as written, so `DEMO 6.1.2` registers as `DEMO 6` and `1`. Live installs of controlled archived demo media confirm this split for non-numeric versions that the earlier digit-only model could not project. The installed uninstaller is `UnDeploy.exe` for x86 and `UnDeploy64.exe` for x64. Mixed media keeps the two source payloads distinguishable as `UnDeploy32.exe` and `UnDeploy64.exe`, then installs the selected x86 payload as `UnDeploy.exe`. Header66-era runtimes select an `UnDeployXP.exe` payload on Windows versions before 6.0. Header66 and Header70 always quote the log path and never quote the executable, producing `<InstallLocation>\<Uninstaller>.exe "<InstallLocation>\Deploy.log"`. Header74 runtimes instead quote each resolved path exactly when it contains a space, so the canonical `"<InstallLocation>\<Uninstaller>.exe" "<InstallLocation>\Deploy.log"` form matches every standard install location while a space-free custom folder stays unquoted. The application URL is written to both `HelpLink` and `URLInfoUpdate` with a publisher-URL fallback when no application URL is configured, and the block is skipped only when both URLs are empty. This gate is byte-identical in every locator-based generation from 6.0.1 through 7.7.0. The publisher URL is written to `URLInfoAbout`. `DisplayIcon` is written only when the project defines an application icon. The parser does not decode the icon reference and leaves the value unresolved. DeployMaster also writes the deployment-log path to the `<DisplayName>` value under `Software\JGsoft\DeployIT` in the same registry view as the uninstall key, next to a runtime-generated `Stub` value holding the setup source path. `EstimatedSize`, `InstallDate`, and the log file name itself depend on runtime state, and a reinstall over an existing deployment registers an indexed name such as `Deploy2.log`.

The quoting route boundary was verified against the extracted runtime core of every archived generation. The 6.0.1, 6.1.2, 6.5.2, 6.5.3, and 7.1.1 cores build the uninstall command as one fixed four-string concatenation that quotes the log unconditionally and never quotes the executable. The 7.2.0, 7.6.0, and 7.7.0 cores replace it with the space-conditional per-path build, so the route change coincides exactly with the Header74 format boundary.

Neither the builder nor any runtime generation writes `SystemComponent`, `QuietUninstallString`, or other ARP visibility attributes for the built-in entry. Byte searches of the 7.7 builder and the 6.0.1 through 7.7 runtime cores find no such value names in any encoding, the builder UI exposes no visibility control across its Project, Identity, Media, Registry, File Types, Portable, and Finished tabs, and the shipped help states that the built-in Add/Remove Programs entry exists regardless of other settings. Only Registry-tab records can create additional uninstall keys, including hidden ones, so every non-built-in ARP row is custom evidence (never a built-in variant).

### Command-line and portable routes

Locator-based runtimes accept `/s` and `/silent` for unattended installation and `/appfolder`, `/appcommonfolder`, `/appmenu`, `/userdata`, and `/temp` for path overrides. `/nodesktop` suppresses desktop shortcuts. Mixed-architecture media can expose `/32`. Header74 dual-scope media can expose `/userall`; older `Header66` media does not carry that route. The parser reports the complete command vocabulary separately from the WinGet-facing silent and install-location pair.

Header70 and Header74 runtime cores contain `/noadmin`, which skips the elevated relaunch and forces the unelevated route. The relauncher strips the token when re-invoking elevated, and the unelevated path also skips DeployIT `Stub` registration. The parser reports this switch only after finding the exact token in the bounded embedded runtime. Header66 media does not contain `/noadmin`: its relauncher uses `/elevate /silent`. The relaunch protocol also uses internal mode markers `/components`, `/advanced`, `/usercurrent`, or `/userall`; token presence does not make those user-facing scope overrides, so they stay out of `CommandLineSwitches` unless direct invocation behavior is independently validated. Switch comparison lowercases the parameter first.

Portable behavior is compiled into the package-settings record as `Never`, `UserChoice`, or `Always`. A non-`Never` value is not enough to prove a usable command line: the parser expands one bounded runtime core and requires the exact UTF-16 `/portable` token before exposing that switch. `Always` suppresses the normal installation route and built-in ARP registration. `UserChoice` retains both normal and portable behavior. The generated uninstaller accepts `/silent` independently of the setup switch.

Classic 2.5.x runtime images contain no referenced unattended switch table or bounded slash-token route. They are treated as interactive-only and do not inherit switches from later DeployMaster releases. A classic packaged support DLL now raises the same `DeployMaster.Installability.SupportDllEffectsOpaque` manual-validation diagnostic and `SupportDllEffects` unresolved field as modern media, because the classic runtime invokes it identically.

### Installation and maintenance state

Normal installation writes files selected by components and architecture, applies registry and association records, runs configured completion payloads, writes `Deploy.log`, installs the architecture-selected `UnDeploy` runtime, and creates the built-in uninstall key. The deployment log is the uninstaller's state database; deleting or renaming it can make the ARP command unusable even when the executable remains.

An update can select a different deployment-log filename when the previous file remains, such as `Deploy2.log`. The `Software\JGsoft\DeployIT` value and `UninstallString` must therefore agree on the same runtime-selected log. Static output represents the canonical first-install path and labels `EstimatedSize`, `InstallDate`, the source `Stub`, and indexed log names as runtime-generated evidence.

Portable-only installation skips the built-in uninstall registration and ordinary host-system changes. Custom support DLLs and explicitly authored registry actions can still have opaque behavior, so their presence remains a separate validation boundary.
