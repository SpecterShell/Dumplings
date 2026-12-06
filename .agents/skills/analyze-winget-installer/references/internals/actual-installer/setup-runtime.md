# Actual Installer setup runtime

See the [family overview](overview.md) for supported formats and source references.

## Parsing behavior

### Runtime phases

The exact internal call graph varies by generation, but published behavior and compiled metadata establish the following logical phases.

```text
startup
  |
  +-- initialize and validate setup media
  +-- parse command line and setup parameters
  +-- select language
  +-- evaluate operating-system, architecture, disk, network, and prerequisite requirements
  +-- choose install level and obtain elevation when required
  +-- resolve variables and installation directory
  +-- detect existing Product GUID and choose clean/update behavior
  +-- present or skip configured interface pages
  +-- materialize selected file records
  +-- apply registry, association, shortcut, and command records
  +-- create uninstaller and Apps & Features state when enabled
  `-- report success, cancellation, warning, or failure exit code
```

A static table record proves configuration intent; it does not prove unconditional reachability. Requirements, custom variables, silent policy, existing-version checks, user choices, update mode, and HALT operations can terminate the runtime before later records execute.

### Installation levels

Current media serializes `InstallLevel` in `[Setup]`.

| Value | Supported scopes | Default scope | Scope command line |
| --- | --- | --- | --- |
| `0` | current user | user | none needed |
| `1` | all users | machine | none needed |
| `2` | user and machine | machine | `/CU` for user; `/RUNAS /ALL` for machine |
| `3` | user and machine | user | `/CU` for user; `/RUNAS /ALL` for machine |

The parser returns no single `Scope` for values 2 and 3. It exposes both `SupportedScopes`, a `DefaultScope`, and the documented scope switches. A scope override is valid only when the compiled policy permits that route. A machine-only 8.0 builder setup remained machine scope when tested with `/CU`.

Historical media without `InstallLevel` uses administrator-related configuration plus the PE requested-execution level. This is weaker than an explicit current-generation policy and should not be generalized to unverified releases.

### Elevation and token behavior

`/RUNAS` launches the setup as administrator. `/ALL` selects all-users installation. It does not independently prove that the current process already has the required token. Current "Modern" interface configurations can defer elevation until the Install action, which permits the runtime to preserve the original interactive user's identity for selected HKCU operations.

The PE requested-execution level is useful evidence, but it is not identical to WinGet scope. A dual-scope setup can begin unelevated, select machine scope, and then elevate. Conversely, a setup compiled to run as administrator can still contain explicit HKCU records whose target identity depends on the launch route.

### Documented setup switches

Setup switches are case-insensitive. Paths containing spaces require quoting.

| Switch | Runtime behavior | Parser or authoring consequence |
| --- | --- | --- |
| `/S` | Silent installation | Exposed as the silent switch |
| `/N` | Skip system requirement and prerequisite checks | Risky override; not suggested as a normal manifest switch |
| `/D "path"` | Set destination folder | Exposed as install-location switch |
| `/DFC` | Prevent destination changes | Policy switch (unnecessary for ordinary unattended install) |
| `/L` | Write errors to `%TEMP%\AISETUPLOG.TXT` | Fixed log destination (no WinGet log-template support) |
| `/LNG "language"` | Select an included setup language | Artifact-specific; not projected without locale evidence |
| `/X "text"` | Populate `<ExtraVar>` | Custom project input (not a family default) |
| `/RUNAS` | Relaunch as administrator | Used with supported machine-scope route |
| `/ALL` | Select all users | Used with `/RUNAS` for supported machine-scope route |
| `/CU` | Select current user | Used only when the compiled install level permits user scope |

The setup filename can also populate `<ExtraVar>` from text after `_` or `-` unless disabled by a setup parameter. This means renaming a setup can change project logic. The parser does not derive metadata from this runtime value.

The generated uninstaller accepts `/S` for silent removal. VM-observed built-in registrations store the generated path without quotes in `UninstallString` and omit `QuietUninstallString`. `UninstallerCommandEvidence` preserves that ARP value and separately provides a quoted silent invocation. Literal custom ARP writes remain authoritative when they explicitly provide either command.

### Success and exit codes

The setup runtime documents the following process exit codes as runtime protocol; not all of them map to automatic WinGet manifest recommendations.

| Code | Meaning |
| ---: | --- |
| `0` | Installation completed successfully |
| `1` | Setup media is corrupt |
| `2` | Original process closed after starting an elevated child |
| `3` | Custom setup font registration failed |
| `4` | Language file is missing |
| `5` | A prerequisite was not installed |
| `6` | Insufficient disk space |
| `7` | Required network access failed |
| `8` | User cancelled while handling a running application |
| `9` | Installation failed, including access-denied cases |
| `10` | Noncritical warning, such as a shortcut failure |
| `11` | User cancelled before installation |
| `12` | Update-only setup found no installed target |
| `14` | Installed target version is outside the update package range |
| `15` | A custom-variable `HALT()` stopped setup |
| `16` | A command `HALT()` stopped setup |
| `17` | A newer version is already installed |
| `18` | External data file for "Setup EXE + Data" is missing |
| `19` | Pre-install update check found a newer release and halt-on-new-version was enabled |
| `21` | Temporary directory creation failed |
| `22` | Temporary ZIP creation failed |
| `23` | Temporary payload extraction failed |
| `24` | 64-bit Windows is required |
| `25` | 32-bit Windows is required |
| `26` | Windows version is unsupported |
| `27` | Silent installation is prohibited by setup parameters |
| `28` | Installation directory is empty |
| `29` | Required custom components are unselected |
| `99` | Setup initialization failed |
| `100` | Setup file could not be opened due to access denial |

The parser returns the complete documented table as `ExitCodeEvidence` and leaves `InstallerSuccessCodes` empty because code 0 is the ordinary WinGet success default. This evidence is for diagnosis and manifest authoring review. Do not copy the complete runtime table into every manifest.

### Update mode

Existing-product detection searches uninstall keys for the configured application GUID in HKCU and HKLM. The project can uninstall, uninstall silently, update in place, allow side-by-side versions, or ask the user. In update mode, the destination cannot be changed. If the GUID is absent because uninstaller or Programs and Features registration is disabled, the update setup falls back to a clean installation path.

An update installer can invoke the installed uninstaller and wait. Static outer-setup switches do not establish the exact child uninstaller command or its behavior.

### Online and external-data media

Variables and commands can fetch network content. Current online builder media can leave `AppVersion=<V>` and obtain the final value at runtime. The parser decodes recognized `DOWNLOAD:`, `GETURL`, and `GETFILE` sources into `MediaInfo` and `ExternalPayloads`, reports the dynamic field, and does not fetch its source.

The "Setup EXE + Data" mode stores application source content beside the setup in a separate 7z/LZMA data file. Hybrid media can also retain numbered ZIP payloads. The parser exposes the compiled `DataFileName`. `Get-ActualInstallerInfo -CompanionFile` validates a literal filename and positive declared size when available, checks the 7z catalog, and uses that catalog for bounded main-executable analysis. `Expand-ActualInstallerInstaller` needs the explicit local archive for installed-payload extraction when the setup declares one. Neither command searches for or downloads the file. The documented missing-data exit code is 18.

## Metadata projection

### Registry redirection behavior

Published runtime behavior adds two important qualifications to literal registry roots.

- HKCU normally refers to the account represented by the active token. If setup is launched elevated, that can be the administrator account. Current Modern-interface split elevation can retain the original user when all-users or ask-user policy is configured and "Run as administrator" is not preselected.
- An unelevated write authored for HKLM can be redirected to HKCU. The `-noChangeRootKey` setup parameter disables this fallback and can expose access-denied failures. `-IgnoreRegistryWriteErrors` suppresses registry-write error messages.

The parser does not emulate token splitting. It preserves explicit roots, resolves `HKDE` from the compiled default scope, and reports recognized setup-parameter policy such as root fallback and ignored write errors. VM validation is required when final hive identity affects ARP or association matching.

### Architecture and registry view

Actual Installer documentation ties the generated setup bitness to the required operating-system architecture. A 64-bit-only project can produce a native 64-bit setup that uses 64-bit Program Files and registry view. Other projects commonly use a 32-bit runtime and 32-bit registry view, including WOW6432Node on 64-bit Windows.

The parser interprets the older Boolean `x64`/`64-bit` keys and the builder's `SystemType` enum. Value `0` is the `32 & 64 bit` option and uses 32-bit filesystem and registry layout, value `1` is `64-bit only`, and value `2` is `32-bit only`. A controlled 9.6 runtime reads `SystemType` as an integer, then uses `dec eax` and `setz` to set its 64-bit-layout flag only when the parsed value equals `1`. This confirms the 32-bit layout for the known values `0` and `2`. Unknown values remain unresolved because a future runtime could add another enum member. Through builder 9.8, even the 64-bit-only route can use an x86 setup stub that disables WOW64 redirection at runtime. Version 10.0 and later can emit a native x64 stub. Media without an architecture key falls back to native setup PE bitness. PE machine type, setup runtime bitness, required OS architecture, registry view, and every payload binary's architecture remain separate facts.

### Uninstaller and ARP

#### Built-in registration gate

Actual Installer writes its application GUID to an uninstall key only when both the uninstaller and Programs and Features visibility are enabled. This gate also controls whether an update installer can discover the installed product through the built-in route.

```text
Include Uninstaller = true
AND Show in Programs and Features = true
  |
  +-- create visible uninstall key
  +-- use Product GUID as key identity in supported generations
  `-- permit GUID-based update detection

otherwise
  `-- no built-in visible product registration
```

The parser evaluates `Uninstall` and `ShowAddRemove` or `ShowInAddRemovePrograms`. Visibility defaults to the uninstaller setting when the explicit visibility key is absent. If the gate is false, ProductCode and `AppsAndFeaturesEntries` remain empty even when a GUID string exists elsewhere in the configuration.

#### ProductCode

Modern supported media stores a brace-delimited application GUID. The parser accepts only the canonical GUID form and returns it as ProductCode after the built-in visibility gate passes.

Cabinet4 media can enable Programs and Features without exposing a Product GUID. VM validation of the official 4.8 builder installer proves that this runtime uses literal `AppName` as the uninstall-key name and writes `AppName AppVersion` as `DisplayName`. The parser applies that route-specific rule. Cabinet3 still has no completed installed-state observation, so it emits `ActualInstaller.ARP.LegacyKeyUnresolved` without assuming Cabinet4 behavior.

Custom registry records can create an uninstall key under another name. The parser groups literal root, view, and key identity, rejects hidden or incomplete groups, and projects a visible custom entry only when `DisplayName` is resolved. A single complete custom entry can supply ProductCode when no built-in Product GUID is active. Multiple custom entries remain ambiguous.

#### Hive and view

The ordinary built-in key is located below:

```text
HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\<ProductGUID>
HKLM\Software\Microsoft\Windows\CurrentVersion\Uninstall\<ProductGUID>
```

User scope selects HKCU and machine scope selects HKLM. A 32-bit setup uses the 32-bit registry view on 64-bit Windows. A validated x64-compliant setup uses the 64-bit view. Dual-scope media has no unconditional single hive until the launch route selects one.

Custom HKCU/HKLM records are subject to the runtime's token and root-redirection behavior described in [setup runtime](setup-runtime.md). Literal configuration is therefore evidence of requested write semantics, while checkpointed installed state remains authoritative for an unusual elevation route.

#### Built-in values

The current parser projects this static tuple where each source value is literal and its path resolves. Cabinet4 substitutes literal `AppName` for ProductCode and appends a literal `AppVersion` to DisplayName:

```text
ProductCode              Product GUID
DisplayName              AppName
DisplayVersion           literal AppVersion
Publisher                CompanyName or Publisher
InstallLocation          resolved installation directory
DisplayIcon              installation directory plus main executable
UninstallString          installation directory plus configured/default uninstaller
InstallerType            exe
```

The parser defaults the uninstaller filename to `Uninstall.exe` when uninstallation is enabled and no explicit name is present. It does not currently prove exact command quoting, arguments, or the silent suffix across every generation, so `QuietUninstallString` remains null.

`DisplayIcon` is derived only when both installation directory and main executable resolve. It is not guessed from the outer setup icon.

#### VM-validated 5.2 tuple

A silent installation of the 5.2 builder setup produced the following visible machine-scope 32-bit entry on a 64-bit VM:

```text
Key               HKLM\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\{318020E9-4E14-DAB0-1CE4-2EE91C6FF5D0}
DisplayName       Actual Installer
DisplayVersion    5.2
Publisher         Softeza Development
InstallLocation   C:\Program Files (x86)\Actual Installer
DisplayIcon       C:\Program Files (x86)\Actual Installer\AInstaller.exe
UninstallString   C:\Program Files (x86)\Actual Installer\Uninstall.exe
```

The parser's manifest-safe paths for this fixture are `%ProgramFiles(x86)%\Actual Installer`, `%ProgramFiles(x86)%\Actual Installer\AInstaller.exe`, and `%ProgramFiles(x86)%\Actual Installer\Uninstall.exe`. This comparison validates the tuple for that route and fixture.

#### VM-validated 4.8 tuple

A silent installation of the 4.8 builder setup completed with exit code 0 and produced a visible machine-scope 32-bit entry whose key was the literal application name:

```text
Key               HKLM\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Actual Installer
DisplayName       Actual Installer 4.8
DisplayVersion    4.8
Publisher         Softeza Development
InstallLocation   C:\Program Files (x86)\Actual Installer
DisplayIcon       C:\Program Files (x86)\Actual Installer\AInstaller.exe
UninstallString   C:\Program Files (x86)\Actual Installer\Uninstall.exe
```

#### Generated uninstaller

Metadata containers can carry helper material used to create the final uninstaller. A logical `[Files]` record can also lack a direct payload entry because its output is generated at installation time. `GeneratedOutputs` classifies these records and names a unique `AUninstall.exe`, `AIUninstall.exe`, or `Uninstall.exe` helper when present. A repeated logical destination already supplied by another physical record is classified as `DuplicateLogicalRecord` and is omitted from missing-file reports.

Installed-state comparisons established that the 5.2, 8.0, and 8.4 runtimes copy the selected uninstaller helper byte for byte. The physical route catalog therefore marks Cabinet5 and numbered-ZIP generated uninstallers as `ExactCopy`. Ordinary extraction writes the helper to the configured installed uninstaller path. `Expand-ActualInstallerInstaller -MetadataEntries` remains available for inspecting the original helper under `_actual\metadata`. Cabinet3, Cabinet4, and generated updater helpers remain evidence-only because their final output bytes have not been verified.

The generated uninstaller documents `/S` for silent removal. VM-observed built-in ARP entries store the unquoted uninstaller path in `UninstallString` and do not add a `QuietUninstallString`. `UninstallerCommandEvidence` therefore returns the registry value separately from a safely quoted `<uninstaller> /S` invocation. A concrete package can add custom commands, running-application checks, or retained files, so successful silent removal still requires VM evidence when these details matter.

#### Update detection

Update installers search both user and machine uninstall roots for the application GUID. The project can then update in place, remove the old release, install side by side, or ask. The Product GUID therefore participates in both ARP identity and update behavior.

If built-in registration is disabled, update detection cannot use this path even if payload files are present. The runtime then follows clean-install behavior unless custom logic finds the product separately.

#### Custom ARP writes

`[Registry]` can create explicit keys directly below the uninstall roots. The parser decodes literal path, value name, type, value, overwrite/removal policy, and view, groups rows by case-insensitive root/view/key identity, and returns each complete group as `CustomAppsAndFeaturesEvidence`.

A group with `SystemComponent` set to a nonzero integer is hidden and is not projected as a visible entry. A group without a resolved nonempty `DisplayName` is incomplete. Resolved `DisplayVersion`, `Publisher`, `InstallLocation`, `DisplayIcon`, `UninstallString`, and `QuietUninstallString` remain available in the group's value dictionary, while the schema-facing Apps & Features entry contains only supported manifest fields.

Conditions, `HKDE`, split elevation, root redirection, custom variables, and command-side registry writes can still make the final result scope-dependent. Multiple complete custom keys produce `ActualInstaller.ARP.MultipleCustomEntries` and leave ProductCode unset.

#### Visibility and hidden entries

The built-in "Show in Programs and Features" option is an enablement gate distinct from a `SystemComponent=1` hide mechanism. When disabled, published behavior says the product GUID is not registered through the built-in route. An explicit custom registry row could still write `SystemComponent`. That is package-specific evidence and requires the row to be decoded literally.

#### ARP confidence rules

- A Product GUID alone does not prove that the setup writes a visible entry.
- A visibility option without an exposed legacy key identity does not justify a guessed ProductCode.
- An outer PE product name does not replace `AppName` or the installed `DisplayName`.
- A helper template is not the installed uninstaller.
- A default scope is not the selected hive for every dual-scope execution.
- Explicit custom uninstall keys remain separate from the built-in Product GUID route.

## Limits and gaps

### Silent-install validation boundary

`/S` proves a documented silent route, but project policy can still reject it with code 27, requirements can stop it, a prerequisite can fail, or custom commands can display UI. Package authoring should validate the concrete setup in a checkpointed VM when such records are present.
