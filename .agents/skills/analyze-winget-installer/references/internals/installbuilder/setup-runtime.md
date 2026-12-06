# InstallBuilder setup runtime

See the [family overview](overview.md) for supported formats and source references.

## Parsing behavior

### Runtime phases

InstallBuilder evaluates project rules, unpacks selected folders, applies actions, creates its uninstaller and built-in ARP entry, and may launch presentation actions. Static analysis preserves the phase because the same registry or execution action has different manifest meaning depending on when it runs.

```text
initialization and startup actions
project parameters, modes, pages, and component choices
preInstallationActionList
readyToInstallActionList
repeat for each selected folder:
  unpack folder files
  folder-owned actionList
postInstallationActionList
create built-in uninstaller and optional Windows ARP row
postUninstallerCreationActionList
final-page and presentation actions
```

Failure, cancellation, and rollback lists operate on an unsuccessful transaction. Uninstallation lists remove or alter installed state later. Neither route is merged into the successful default-install projection.

### Lifecycle classes

| Lifecycle | Representative lists | Static use |
| --- | --- | --- |
| `Installation` | pre-install, ready-to-install, folder, post-install, post-uninstaller-creation | Eligible for installed-state projection when conditions and values resolve |
| `Presentation` | final-page, pre-show, post-show, page actions | Application launch and UI evidence only |
| `Initialization` | initialization and startup | Parameter setup or prerequisite probing (no persistent state by default) |
| `Rollback` | rollback, aborted, cancel, failure, error | Failure cleanup evidence |
| `Uninstallation` | action lists whose phase names contain uninstall | Removal behavior |
| `Unknown` | unrecognized list owner | Preserved without installed-state claims |

Nested `actionGroup`, `if`, and `while` containers do not create a new lifecycle. Their leaf actions inherit the nearest named action list and all enclosing conditions.

### Installation modes

The project can restrict `allowedInstallationModes`. An omitted or empty allowlist keeps the runtime's normal interactive and unattended support. A project that excludes `unattended` is interactive-only even though the launcher contains generic unattended-mode strings.

| Structural route | Silent switch | Progress switch | Reason |
| --- | --- | --- | --- |
| `LegacyMetakit` 3.x and 4.x | `--mode unattended` | Not claimed | The runtime documents unattended mode but predates `unattendedModeUI` |
| CookFS-era or project with `unattendedModeUI` | `--mode unattended --unattendedmodeui none` | `--mode unattended --unattendedmodeui minimal` | Explicit UI mode overrides a project default such as `minimal` or `minimalWithDialogs` |

`InstallModes` includes `interactive` when any non-unattended mode remains allowed, `silent` when unattended is allowed, and `silentWithProgress` only when the runtime supports `unattendedModeUI`. WinGet has no InstallBuilder defaults, so these source-proven switches must be authored when the modes are used. Legacy runtimes without `unattendedModeUI` copy `--mode unattended` into both WinGet silent switch fields while retaining only `silent` in the mode list.

### Installation directory and logging

The installation directory is a project parameter, normally `installdir`, with `cliOptionName` set to `prefix`. The manifest switch is derived from the compiled name when the parameter is customized; never assume `--prefix`.

```text
normal install-location switch: --prefix "<INSTALLPATH>"
custom parameter route:         --<cliOptionName> "<INSTALLPATH>"
installer log:                  --debugtrace "<LOGPATH>"
```

The command-line value can change subsequent folder destinations, registry values, shortcuts, and child-process arguments. Static metadata reports the compiled default. VM validation must use the actual override when testing those effects.

### Exit behavior

InstallBuilder projects and nested actions can define additional failure paths, so the parser does not return a universal nonzero success-code list. Treat exit code zero as the normal expected result only after the selected package and switches are exercised. A child process or custom script can fail after the outer runtime has already changed state, and a successful outer code does not prove that a nested installer completed.

### Installed application architecture

Launcher architecture does not establish installed application architecture. InstallBuilder can carry Java bytecode, AnyCPU .NET assemblies, mixed x86/x64 native files, scripts, or architecture-specific components. `PrimaryExecutableCandidates` identifies embedded executables referenced by shortcuts and execution actions. `-AnalyzePrimaryExecutables` extracts a bounded subset plus adjacent DLL and .NET sidecars and passes them to shared PE architecture and dependency analysis.

The default analysis remains metadata-only to avoid decompressing large payload pages. Author `Architecture` from the analyzed application payload or trusted vendor artifact selection; the setup stub alone is insufficient.

### Nested execution

InstallBuilder can package and execute prerequisite installers or application setup programs. The parser distinguishes three cases:

| Purpose | Typical phase | Interpretation |
| --- | --- | --- |
| Installer action | pre-install, ready-to-install, folder, or post-install | Candidate nested installer that may own ARP or dependencies |
| Application launch | final page or presentation phase | First-run evidence (separate from outer installer identity) |
| External helper or script | any phase | Opaque side effects unless independently analyzed |

Outer switches do not automatically pass through to a nested setup. If a nested candidate creates the visible ARP row, analyze that payload separately and validate the composed behavior in the VM.

### Java and .NET detection

`autodetectJava` can restrict accepted Java versions, vendor, architecture, and JRE versus JDK. `autodetectDotNetFramework` can restrict .NET Framework versions. These actions can set project variables, show dialogs, download or execute prerequisites, or abort. The parser returns their structured constraints as `RuntimeRequirements` but does not convert them directly to WinGet package dependencies.

### Upgrade installations

`installationType` and project logic can implement upgrade-only or maintenance behavior. An upgrade can find and reuse an existing installation directory or ARP key, migrate values, remove an older uninstaller, or suppress creation of a second entry. Static parsing must not invent a new ProductCode when no fresh key is proven. VM validation should compare both clean installation and upgrade from the accepted prior version when the project contains upgrade logic.

### Dynamic Tcl and external state

InstallBuilder can evaluate Tcl expressions, scripts, registry and filesystem probes, downloaded data, and external command results. Dumplings exposes exact source and known variable evidence in `DynamicProjectLogic`, but never evaluates it on the host. Review deterministic expressions manually. Validate host-dependent behavior in an isolated VM with the target state configured explicitly.

## Metadata projection

### Scope and elevation

Package scope comes from the effective registry and installation route and ignores `installationScope`. The parser combines these signals:

1. A resolved built-in HKLM ARP route establishes machine-oriented installed state.
2. Effective literal HKLM or HKCU uninstall writes establish their corresponding registry scope.
3. `requireInstallationByRootUser` can require an already elevated caller.
4. The PE requested execution level determines whether the launcher asks Windows to elevate itself.
5. A resolved default destination under Program Files supports machine-scope inference when stronger evidence is absent.

`requireAdministrator` maps to WinGet `ElevationRequirement: elevatesSelf`. A project that requires administrator state without a self-elevating PE maps to `elevationRequired`. An `asInvoker` PE is not proof of user scope if project logic later writes HKLM through a helper or child process.

A project can branch on `${installer_is_root_install}` and write HKCU in one branch and HKLM in another. When both routes are structurally present but runtime selection is unresolved, return dual-scope evidence and require VM validation without picking one hive.

### Shortcut scope

`installationScope` controls whether Start Menu and desktop shortcuts are created for the current user or all users. It does not select the installation directory, ARP hive, process elevation, or registry view. Keep it under `ShortcutScope`. Do not project it as WinGet `Scope` by itself.

### Registry view and 64-bit mode

The Windows launcher and project can select different views:

| Evidence | Registry and path consequence |
| --- | --- |
| Native x64 or ARM64 launcher | Native 64-bit registry view and Program Files projection |
| x86 launcher with `windows64bitMode=1` | 64-bit registry and Program Files behavior despite the x86 process image |
| x86 launcher without 64-bit mode | 32-bit registry view and `%ProgramFiles(x86)%` defaults |

Native Windows x64 runtimes appeared in InstallBuilder 19.5. That release boundary helps select expectations but cannot replace the actual PE machine and project flag.

### Component and platform selection

The default payload is the intersection of physically packaged files and project selection:

```text
packaged file
AND component selected by default
AND folder selected by default
AND platform list accepts Windows runtime
AND inherited condition rules resolve true
= default installed payload
```

False conditions move files to `ExcludedPayloadFiles`. Unknown conditions move them to `ConditionalPayloadFiles`. Command-line component selection, UI choices, filesystem tests, and target-state probes can make the VM result differ from the static default. Use the same mode and parameters during validation.

### Registry and system actions

Installation actions are applied in order after condition evaluation and variable expansion. `setEnvironmentVariable` affects only the installer process. Persistent environment variables, PATH changes, services, scheduled tasks, fonts, shared-DLL references, ACLs, registry rows, and associations are separate runtime actions whose scopes and removal behavior come from their compiled properties.

The parser does not execute service commands, task commands, scripts, DLL calls, or child processes. Password-bearing service and scheduled-task properties are redacted. An unresolved rule prevents that action from becoming authoritative installed-state evidence.

### VM evidence from current media

The current InstallBuilder 26.8.0 x64 builder installer was validated as a machine-scope package. Its visible 64-bit ARP tuple, generated uninstall command, installation directory, silent install behavior, exit code zero, silent uninstall behavior, and removal of both ARP and the installation directory matched the static projection. This validates that fixture and route. It does not eliminate the need to test custom third-party project logic.

### Uninstaller and ARP

#### Built-in registration gate

InstallBuilder's built-in Windows uninstall registration is active only when all three conditions are true:

```text
installationType == normal
AND createUninstaller == true
AND createWindowsARPEntry == true
= built-in Windows ARP row
```

`installationType=upgrade` can reuse or update an existing installation without creating a fresh deterministic row. `createUninstaller=false` disables the built-in row even if `createWindowsARPEntry` remains true. A project can still create a custom uninstall row through explicit registry actions.

#### Built-in ProductCode

The built-in uninstall subkey is `windowsARPRegistryPrefix`. Its documented default is `${project.fullName} ${project.version}`. Dumplings resolves only deterministic project substitutions and uses the resulting subkey leaf as WinGet `ProductCode`.

```text
HKLM\Software\Microsoft\Windows\CurrentVersion\Uninstall\<windowsARPRegistryPrefix>
```

This ProductCode is an arbitrary registry identity and is never an MSI GUID. Preserve spaces, punctuation, and case as written by the runtime. If the prefix contains a runtime-only variable, return no authoritative ProductCode and report the unresolved variables.

#### Built-in hive and view

The built-in route writes HKLM. Registry view comes from the native launcher or `windows64bitMode`:

| Runtime evidence | Built-in key view |
| --- | --- |
| x86 launcher and `windows64bitMode=0` | 32-bit uninstall view, physically under WOW6432Node on a 64-bit OS |
| x86 launcher and `windows64bitMode=1` | 64-bit uninstall view |
| native x64 or ARM64 launcher | 64-bit uninstall view |

Do not encode `WOW6432Node` into `RegistryKey`. Keep the logical path and the separate `RegistryView` property.

#### Built-in values

The parser reconstructs these values from project properties and runtime defaults:

| ARP value | Source |
| --- | --- |
| `DisplayName` | `productDisplayName`, default `${product_fullname}` |
| `DisplayVersion` | resolved project `version` |
| `Publisher` | resolved project `vendor` |
| `UninstallString` | quoted resolved `uninstallerDirectory\uninstallerName.exe` |
| `DisplayIcon` | `productDisplayIcon` |
| `InstallLocation` | resolved `installdir` default |
| `URLInfoAbout` | `productUrlInfoAbout` |
| `Comments` | `productComments` |
| `Contact` | `productContact` |
| `HelpLink` | `productUrlHelpLink` |
| `NoModify` | fixed integer `1` |
| `NoRepair` | fixed integer `1` |

The generated uninstall command is quoted even when the path contains no space. A missing `.exe` suffix on `uninstallerName` is completed before path construction. `QuietUninstallString` is not inferred because the built-in project fields do not prove a separate quiet command.

`EstimatedSize` and `InstallDate` are generated from runtime installation state and remain null during static parsing. Do not calculate `EstimatedSize` from packaged payload lengths because component selection, generated files, downloaded resources, and child installers can change the result.

#### Custom registry ARP entries

Persistent `registrySet` actions can add, replace, supplement, or hide uninstall keys. Dumplings groups effective writes by root and authored key, resolves the key after deterministic substitutions, and interprets values only beneath the Windows uninstall path.

```text
HKLM or HKCU
`-- Software\Microsoft\Windows\CurrentVersion\Uninstall\<key>
    +-- DisplayName
    +-- DisplayVersion
    +-- Publisher
    +-- UninstallString and QuietUninstallString
    +-- DisplayIcon and InstallLocation
    +-- URLInfoAbout, Comments, Contact, HelpLink
    +-- SystemComponent
    +-- NoModify and NoRepair
    `-- EstimatedSize and InstallDate
```

The subkey leaf becomes the custom ProductCode. Registry view follows an explicit action view when present and otherwise uses the project context. A custom row can exist beside the built-in row or can target the same identity and override selected values.

#### Operation order

ARP reconstruction respects runtime phase order. This matters because InstallBuilder creates its built-in row after `postInstallationActionList` and before `postUninstallerCreationActionList`.

```text
preInstallationActionList registry changes
readyToInstallActionList registry changes
folder actionList registry changes
postInstallationActionList registry changes
create built-in uninstaller and ARP row
postUninstallerCreationActionList registry changes
```

A deterministic delete of the built-in key during an earlier phase is followed by built-in recreation. The same delete in `postUninstallerCreationActionList` removes the final row. A value-level delete clears only the matching projected property. A conditional final delete leaves the identity uncertain without proving it absent.

#### Visibility

A row is visible when it has an effective `DisplayName`, its installation condition is true, and `SystemComponent` is absent or false. Any nonzero numeric `SystemComponent` is hidden. Recognized textual true values are also hidden. A condition-dependent `SystemComponent` produces uncertain visibility.

| Collection | Meaning | WinGet use |
| --- | --- | --- |
| `VisibleArpEntries` | Deterministic visible rows | Eligible for `AppsAndFeaturesEntries` |
| `HiddenArpEntries` | Deterministic hidden rows | Evidence only. Never projected as visible package identity |
| `UncertainArpEntries` | Conditional identity or visibility | VM validation required |
| `ArpEntries` | Union of all reconstructed rows | Complete static evidence |

A package that writes only hidden entries returns no WinGet-facing ProductCode. Hidden registration is not converted into a visible row merely because its values look complete.

#### Primary entry selection

When the built-in row survives and is visible, it remains the primary package identity. If project actions deterministically remove or hide it and exactly one custom visible row survives, that custom row becomes primary. Multiple visible custom rows are returned without guessing which one owns the package.

```text
visible surviving built-in row -> primary
else exactly one visible custom row -> primary
else -> no single ProductCode
```

`WritesAppsAndFeaturesEntry` is true when at least one visible row exists, false when the project deterministically creates none, and null when conditional rows or upgrade behavior prevent a conclusion.

#### Conditional and unresolved values

A custom key whose path remains dynamic cannot establish ProductCode. A known key with conditional display values can retain its identity while requiring review of `AppsAndFeaturesEntries`. An unresolved display name, version, publisher, or uninstaller value is reported against the affected field without discarding unrelated metadata.

The exact rule or expression remains in `DynamicProjectLogic`. VM validation should recreate the target files, registry values, command-line parameters, or prior product version that controls the branch.

#### Upgrade behavior

Upgrade projects may discover a previous installation, reuse its directory and uninstall key, update values in place, or remove an older row. Static analysis cannot infer the installed prior version from the current package. When `installationType=upgrade` and no fresh deterministic row is proven, `WritesAppsAndFeaturesEntry` remains unknown and ProductCode remains null.

For packages that publish both clean-install and update launchers, validate the clean installer separately. Do not transfer a ProductCode between artifacts solely because their display metadata matches.

#### Nested installer ownership

An InstallBuilder wrapper can execute MSI, EXE, or prerequisite payloads during installation. The outer project may create its own ARP row, the child may create another row, or project actions may suppress the outer row. `NestedInstallerCandidates` identifies embedded setup-like executions but does not transfer their ProductCode automatically.

Determine ownership from the outer ARP gate, ordered registry actions, nested parser evidence, and VM installed-state differences. An application launched from a final page does not become the installer owner.

#### VM validation procedure

Capture installed-state evidence before installation, after installation, and after first run when the project launches or initializes the application. Compare at least:

- Visible and hidden HKLM 32-bit, HKLM 64-bit, and HKCU uninstall rows.
- Exact key leaf, `DisplayName`, `DisplayVersion`, `Publisher`, and `SystemComponent`.
- `UninstallString`, quoting, uninstaller filename, and install directory.
- Runtime-only `EstimatedSize` and `InstallDate`.
- Clean installation versus upgrade from an accepted prior version.
- Unattended uninstallation and whether the key and install directory are removed.
- Child-installer rows separately from the outer InstallBuilder row.

The current 26.8.0 x64 builder fixture wrote the predicted 64-bit HKLM row with ProductCode `InstallBuilder for Windows 26.8.0`, a quoted `%ProgramFiles%\installbuilder-26.8.0\uninstall.exe` command, `NoModify=1`, and `NoRepair=1`. Silent uninstall removed the row and installation directory. This validates the route for that fixture and does not replace testing custom projects.

#### WinGet projection

`AppsAndFeaturesEntries` contains only nonempty schema-supported values from visible entries: `DisplayName`, `Publisher`, `DisplayVersion`, `ProductCode`, and `InstallerType`. Redundant fields can be removed later by `Optimize-WinGetManifest` according to the default locale and installer-level ProductCode rules.

Do not place `RegistryHive`, `RegistryView`, uninstall commands, URLs, `SystemComponent`, `NoModify`, `NoRepair`, `EstimatedSize`, or `InstallDate` into WinGet `AppsAndFeaturesEntries`. Retain them as analysis evidence.
