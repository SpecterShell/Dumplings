# QSetup metadata model

See the [family overview](overview.md) for supported formats and source references.

## Binary structure

### Execution Engine records

Execution actions are fixed pipe-delimited arrays. Setup actions use `*` sentinels and uninstall actions use `^` sentinels.

| Route | Fields | Commands | Descriptor start | Argument start |
| --- | ---: | ---: | ---: | ---: |
| `LegacyFourCommand` | 59 or 60 | 4 | 20 | 46 |
| `TransitionalFourCommand` | 67 | 4 | 20 | 47 |
| `ModernSixCommand` | 73 | 6 | 20 | 53 |

The QSetup 6 transitional route stores condition arguments at fields 35 through 46 and retains seven observed tail fields at 59 through 65. Those tail values are exposed as `ObservedTrailingFields`. They remain uninterpreted until a non-empty controlled sample establishes their semantics.

Descriptors and arguments live in separate array regions and pair by index. The parser preserves command type, wait policy, phase, stage, parameters, and condition owner. Recognized categories cover process launch, association, registry, INI, environment, architecture state, user interaction, process control, services, COM, fonts, downloads, restarts, Windows Installer, nested execution, filesystem, security, restore points, text files, installer control, and variable state.

Conditions are classified by dependency on filesystem, installed applications, processes, services, operating system, locale, network, printer, registry, environment, hardware, user input, setup state, identity, dialogs, or variables. Host-dependent states remain unresolved. Literal unconditional modes can promote supported effects. Malformed geometry produces a structured diagnostic and never yields shifted fields.

### Setup.txt instruction stream

`Setup.txt` is UTF-8 text compiled into an ordinary QSetup record. Each recognized instruction occupies one logical line in this form:

```text
SET_FLAG;
SET_NAME(value);
// comment
```

Names are case-insensitive `SET_` identifiers containing ASCII letters, digits, and underscores. A directive without parentheses has Boolean value `true`. The optional trailing semicolon is syntax and is not part of the value. Repeated directives are retained in source order because operations such as `SET_SUB_DIR`, `SET_COPY_FILES`, shortcuts, associations, and Execution Engine actions are sequences, whereas scalar settings take a single value. Scalar metadata reads the first value. Unknown and dynamic values remain literal evidence. The parser does not execute QSetup expressions.

Explicit false values (`0`, `false`, `no`, `off`, or `disabled`) disable a Boolean directive even though the line is present. This distinction matters for uninstaller generation and ARP registration. `DirectiveRecords` retains name, value, and source line; `SetupDirectives` groups repeated values by name for scalar and collection lookup.

## Metadata projection

### Setup.txt grammar

`Setup.txt` is UTF-8 text stored as an ordinary QSetup record. Recognized directives are case-insensitive ASCII `SET_` names.

```text
SET_FLAG;
SET_NAME(value);
// comment
```

A directive without parentheses has Boolean value `true`. Explicit `0`, `false`, `no`, `off`, or `disabled` disables it. Repeated values are retained in source order because file groups, shortcuts, associations, and actions are sequences. Scalar metadata reads the first value.

Unknown directives and dynamic values remain literal evidence. The parser does not execute QSetup expressions.

### Installed file projection

`SET_SUB_DIR` changes the destination for following `SET_COPY_FILES` records. QSetup 1 and 2 separate file references with commas; later routes use pipes. A numeric physical prefix is removed from the installed name.

```text
SET_SUB_DIR(<Application Folder>\bin)
SET_COPY_FILES(00001#app.exe|00002#support.dll)

00001#app.exe -> <Application Folder>\bin\app.exe
00002#support.dll -> <Application Folder>\bin\support.dll
```

An embedded descriptor resolves to a validated record. A non-SFX descriptor resolves only from caller-supplied files or directories. `._z` companions are zlib streams. Duplicate or ambiguous companion names fail.

### Path aliases

The parser resolves deterministic Program Files, Common Files, Windows, System32, fonts, local AppData, roaming AppData, ProgramData, user profile, documents, temporary, application, common, and auxiliary aliases. Expansion runs for at most eight passes because configured roots can refer to one another. Literal `.` and `..` segments are normalized after expansion. Escape above the resolved root or an unknown dynamic alias returns no path.

The parser resolves deterministic aliases including Program Files, Common Files, Windows, System32, fonts, Local AppData, roaming AppData, ProgramData, user profile, documents, temporary directory, application folder, common folder, and auxiliary folder. Separator and literal `.` or `..` segments are normalized after alias expansion. Traversal above the resolved root and dynamic or unknown `<...>` aliases return no path.

Alias expansion is recursive for at most eight passes because application, common, and auxiliary roots can refer to one another. Expansion uses manifest-safe environment variables and never substitutes values from the analyst's host. `<AbsoluteDir>` contributes no prefix but still passes through normal path and traversal validation.

### Operations

Current registry and INI records use eight pipe fields; XML records use seven. Empty leading and trailing sentinels are part of the grammar.

```text
SET_PERFORM_REGISTRY_OP(|Root\Key|ValueName|Data|SetupAction|UninstallAction|Type|)
SET_PERFORM_INIFILE_OP( |Path|Section|Name|Value|SetupAction|UninstallAction|)
SET_PERFORM_XMLFILE_OP( |Path|NodePath|Value|SetupAction|UninstallAction|)
```

The parser also accepts the historical short INI and XML directive names. Registry value types map String, Integer, Hex, MultiString, and ExpandString to Win32 kinds. Only literal `Create` and `Create if not Exist` setup actions become registry-write evidence.

`SET_ADD_ASSOCIATION_ITEM` supplies extension, ProgID, command, and icon data. Protocol projection requires a literal class key, `URL Protocol`, and an open command. Conditional or uninstall-only operations stay typed evidence and do not become authoritative manifest fields.

### Shortcuts and environment

QSetup 1 through 3 use compact comma-separated `Name,Target` shortcut records. Later historical media use compact pipe records, and current media use extended records with subfolder, parameters, working directory, window style, icon, icon index, and trailing flags. The parser reports `CompactComma`, `CompactPipe`, or `ExtendedPipe`; unisolated trailing bits remain `ObservedFlags`.

`SET_PERFORM_ENVIRONMENT_OP` uses `Name|Value|Operation|UninstallAction|Scope`. The normalized effect preserves the original scope token and setup/uninstall actions.

### Setup runtime

#### Installation phases

```text
start setup
  -> validate package and companion media
  -> resolve scope, registry view, and path aliases
  -> evaluate operating-system and prerequisite policy
  -> collect required user information
  -> copy selected records according to Setup.txt order
  -> apply registry, INI, XML, association, shortcut, and environment operations
  -> run stage-specific Execution Engine commands
  -> write generated uninstaller and built-in ARP entry
  -> perform completion, launch, or restart actions
```

Physical record order provides storage. `Setup.txt` provides destination and execution order. The two orders need not match.

#### Scope, elevation, and registry view

Explicit all-users or current-user directives take priority. Requested execution level and a deterministic installation root provide fallback evidence. `requireAdministrator` establishes elevation but cannot identify the final hive of every generic registry operation.

QSetup launchers are commonly I386 even when the project enables 64-bit setup state. The setup state controls built-in registry view. Payload architecture is derived separately from selected installed binaries. Do not infer x86 package architecture from the outer launcher.

#### Requirements and conditions

`SET_ALLOWED_OS` can prove an x64-only package when payload evidence is unavailable. .NET requirement directives and `SET_MSI_CODES` are prerequisite evidence. They are not automatically promoted to package dependencies because runtime conditions can skip, download, or launch a prerequisite and because an MSI code does not identify the outer package.

Execution Engine conditions are retained with category and runtime-state requirements. The parser does not evaluate the analyst host's registry, processes, services, locale, hardware, or network. User-interaction predicates receive a dedicated diagnostic so unattended behavior is tested and never assumed.

#### Command-line behavior

The QSetup manual documents `/hide`, `/silent`, and `/InstallDir="<path>"`. `/hide` suppresses the interface and maps to WinGet `Silent`; `/silent` retains progress and maps to `SilentWithProgress`. A compiled User Information dialog requiring name, company, or serial data disables both unattended suggestions.

The Composer compiler and a generated setup have different process-result contracts. The parser does not reuse a documented Composer build result as `InstallerSuccessCodes`. A controlled QSetup 12 `/hide` install and generated uninstall returned zero, but package validation should still capture the exact process exit code.

#### Nested execution

Process-launch actions can invoke EXE, MSI, batch, shell, DLL, prerequisite, or other nested routes. `ExecutedPayloads` returns command, parameters, show mode, wait state, stage, setup or uninstall phase, and condition evidence. Outer QSetup switches do not automatically apply to a nested installer.

Downloads and external DLL calls remain opaque effects. The parser can report a literal URL command or URL without fetching data or predicting child-process registry changes.

#### First-run boundary

QSetup can register associations directly, but the installed application may add more on first run. Compare before-install, after-install, and after-first-run snapshots when complete protocol and extension evidence matters.

### Uninstaller and ARP

#### Built-in registration

Visible built-in registration requires enabled `SET_CREATE_UNINSTALL` and `SET_ADD_UNINSTALL_TO_ADD_REMOVE_PROGRAMS`. The uninstall key and `DisplayName` use `SET_ADD_REMOVE_PROGRAMS_DISPLAY_NAME`, with `SET_PROG_NAME` as the fallback. Display version, publisher, install location, icon, support URL, and update URL come from their corresponding literal directives.

```text
HKLM or HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\<DisplayName>
+-- DisplayName
+-- DisplayVersion
+-- Publisher
+-- InstallLocation
+-- DisplayIcon
`-- UninstallString
```

An explicit machine route projects HKLM and an explicit user route projects HKCU. QSetup's 64-bit setup state selects the 64-bit registry view even when the native launcher is I386. Ordinary I386 state selects the 32-bit view.

#### ProductCode ownership

The EXE ProductCode is the actual visible uninstall-key name. Use it only when registration is proven. A Composer build number, payload filename, nested MSI code, PE product name, or shortcut name cannot substitute for the key.

Literal custom uninstall writes take precedence over the built-in row. Multiple visible custom keys remain separate `AppsAndFeaturesEntries` and leave installer-level ProductCode unresolved. `SystemComponent=1` rows remain in `CustomArpEntries` and `RegistryWrites` but are excluded from visible matching.

#### Uninstaller name resolution

The parser resolves the generated uninstaller in this order:

1. Literal `SET_UNINSTALL_EXE_NAME`.
2. Exact compiled shortcut target tied to `SET_PROG_STAMP`.
3. A formula verified for the structural generation.

The verified historical formula is `UnInstall_<stamp>.exe` through QSetup 7. The verified current formula is `<media>_<stamp>.exe` for QSetup 12. QSetup 8 through 11 remain unresolved when both explicit routes are absent. Archived 8.1, 9.1, 10.0, and 11.0 builder installers all use explicit names and therefore do not prove the blank-name formula.

`Uninstaller.NamingRoute` records the selected evidence. An unresolved generated name prevents the parser from fabricating `UninstallString`. It does not invalidate unrelated metadata.

#### Command quoting

The resolved executable path is quoted when required. A controlled QSetup 12 install confirms the registry stores the expected quoted install location and uninstall command for the generated media-name route. Custom arguments and quiet-uninstall behavior require explicit directive or VM evidence.

#### Ownership conflicts

A nested MSI or EXE can write another visible row. Review `ExecutedPayloads`, custom uninstall writes, and VM snapshots before deciding which row represents the package. Preserve distinct rows when both outer bootstrapper and nested application registrations are visible.

### Setup directives and ARP

The parser accepts identity and installed-state evidence only from literal `SET_*` directives. Presence alone does not enable a boolean directive when its explicit value is `0`, `false`, `no`, `off`, or `disabled`.

Visible built-in ARP registration requires enabled `SET_CREATE_UNINSTALL` and `SET_ADD_UNINSTALL_TO_ADD_REMOVE_PROGRAMS`. The uninstall key and `DisplayName` use `SET_ADD_REMOVE_PROGRAMS_DISPLAY_NAME`, with `SET_PROG_NAME` as the documented fallback. `DisplayVersion`, `Publisher`, `InstallLocation`, icon, support URL, and update URL come from their corresponding literal directives. An explicit uninstaller name is normalized to an `.exe` path. When that field is blank, the parser first searches compiled shortcuts for a target whose leaf is `UnInstall_<SET_PROG_STAMP>.exe`; archived QSetup 1.0, 5.0, and 8.1 media prove this exact compiled route. If no shortcut supplies the target, the format catalog permits only generation-verified formulas: `UnInstall_<stamp>.exe` for QSetup 1 through 7 and `<media>_<stamp>.exe` for verified QSetup 12 media. QSetup 8 through 11 blank-name media remain unresolved because no formula is verified for them.

The built-in uninstall key is `Software\Microsoft\Windows\CurrentVersion\Uninstall\<DisplayName>`. An explicit machine route projects HKLM and an explicit user route projects HKCU. QSetup's 64-bit setup state uses the 64-bit registry view even though the launcher remains I386; ordinary I386 media uses the 32-bit view. If scope remains conditional, the parser can retain the ProductCode identity but does not fabricate a concrete registry root or built-in registry-write set. File associations use the selected scope root when known and otherwise remain class-root evidence.

The parser emits an `AppsAndFeaturesEntries` row only for a proven visible registration. Literal custom uninstall writes take precedence over the built-in row; multiple visible custom keys remain separate entries and leave installer-level `ProductCode` unresolved. `SystemComponent=1` custom rows are retained in `CustomArpEntries` and `RegistryWrites` but excluded from visible matching. A nested MSI code in `SET_MSI_CODES`, an executed prerequisite, or PE version metadata does not replace the outer QSetup ProductCode.

### Other system effects

`SET_ADD_ASSOCIATION_ITEM` supplies literal extension, ProgID, command, and icon evidence. `SET_START_PROGRAM_LINK_ITEM` contains name, target, subfolder, parameters, working directory, window style, icon, and version-dependent trailing flags. `SET_PERFORM_ENVIRONMENT_OP` uses the observed five-field order `Name|Value|Operation|UninstallAction|Scope`.

The builder's current operation pages compile registry and INI items to eight fields and XML items to seven fields, including empty sentinels:

```text
SET_PERFORM_REGISTRY_OP(|Root\Key|ValueName|Data|SetupAction|UninstallAction|Type|)
SET_PERFORM_INI_OP(     |Path|Section|Name|Value|SetupAction|UninstallAction|)
SET_PERFORM_XML_OP(     |Path|NodePath|Value|SetupAction|UninstallAction|)
```

A controlled Composer 12 project compiled through `Composer.exe <project>.qsp /compile /exit` proves the current builder emits the longer names `SET_PERFORM_INIFILE_OP` and `SET_PERFORM_XMLFILE_OP` for the INI and XML pages while keeping `SET_PERFORM_REGISTRY_OP` for registry items. The compiled value strings are copied verbatim from the `.qsp` `[Registry]`, `[IniFile]`, and `[XmlFile]` sections. The parser accepts both the short and long names for the INI and XML pages and records the actual directive name in each decoded record's `Source`. The `.qsp` project file itself is a readable INI document, so controlled one-operation fixtures can be authored by editing a saved project and compiling from the command line.

Registry types map `String`, `Integer`, `Hex`, `MultiString`, and `ExpandString` to the corresponding Win32 value kinds. Only literal `Create` and `Create if not Exist` setup actions become registry-write evidence. Root aliases are normalized without changing the key, deterministic path aliases are resolved inside values, and malformed field counts, roots, types, or integers produce structured diagnostics.

Association projection requires a syntactically valid extension, a literal ProgID, and a create-enabled record. It writes the extension mapping, class description, optional open command, and optional icon as registry evidence. Protocols require a literal class key with a `URL Protocol` value and an open command. They are projected from decoded registry operations and are never inferred from class names or URL-looking commands.

Shortcut records can target files or URLs. QSetup 1 through 3 use a compact comma-separated `Name,Target` record, later historical media use a compact pipe-delimited `|Name|Target|` record, and modern media use an extended pipe record containing subfolder, parameters, working directory, window style, icon, icon index, and version-dependent trailing flags. The parser labels these layouts `CompactComma`, `CompactPipe`, and `ExtendedPipe`; only the extended trailing values remain `ObservedFlags`. Environment operations preserve both normalized user/machine scope and the original scope token. Execution Engine commands and direct directives are projected into typed system-effect collections. Conditions remain attached to each effect and use `Unknown` when runtime state is required.

### Scope, elevation, architecture, and requirements

Scope evidence follows this order: explicit `SET_ALL_USERS` or `SET_CURRENT_USER`, PE requested execution level, then a resolved user or machine installation root. Conflicting or insufficient evidence yields no single scope. `requireAdministrator` proves an elevated route but does not by itself identify every generic registry operation's final hive.

`SET_ALLOWED_OS` can prove that the package runs only on x64 Windows, which supports `PackageArchitecture=x64` when stronger payload evidence is absent. The parser first inspects the configured main payload PE and bounded adjacent DLL and .NET sidecar set. It returns the selected files, payload architecture, imports, CLR target evidence, VC runtime evidence, and recommended package dependencies without automatically authoring them.

`SET_DOT_NET_FRAMEWORK_REQ_VER` and literal GUIDs from `SET_MSI_CODES` are prerequisite evidence. They are not automatically promoted to WinGet dependencies because the runtime can conditionally skip, download, or execute a prerequisite and because an MSI code is not necessarily the outer package's ARP identity.

### Command-line behavior

The QSetup manual defines `/hide`, `/silent`, and `/InstallDir="<path>"` for generated setups. `/hide` is the no-interface route and maps to WinGet `Silent`; `/silent` retains progress and maps to `SilentWithProgress`. The parser exposes both only when the compiled dialogs do not request user name, company, or serial information. Those fields require runtime input and make the artifact interactive-only under the documented behavior.

The Composer build process has its own success result. That result is not the generated setup process result, so the parser does not emit a non-default `InstallerSuccessCodes` value from Composer documentation. A controlled QSetup 12 `/hide` setup and its generated uninstaller both returned zero. Nested Execution Engine commands have independent switches and exit behavior and must be analyzed as separate payloads.

### Installation phases and ownership

At runtime the engine resolves scope and aliases, evaluates requirements and conditions, copies selected records, applies system operations, creates shortcuts and associations, runs stage-specific Execution Engine actions, and writes the generated uninstaller and optional ARP entry. The physical order of records supplies storage, while `Setup.txt` supplies execution and destination order. These orders need not match.

The outer QSetup runtime owns its built-in ARP entry. A nested MSI or EXE can create another visible entry, and an Execution Engine action can delegate most installation work. `ExecutedPayloads` must therefore be reviewed before treating outer metadata or switches as the application's only installed-state owner.
