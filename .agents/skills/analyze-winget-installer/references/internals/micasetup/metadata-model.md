# MicaSetup metadata model

See the [family overview](overview.md) for supported formats and source references.

## Metadata projection

### Generated configuration

MicaSetup v1.0 configures `MicaSetup.Core.Pack` through `UsePack(Action<Pack>)`. Later releases configure an Option object through a transitional `UsePack` host or `UseOptions(Action<Option>)`. MakeMica emits a dense sequence of setter calls in a generated lambda.

```text
Hosting.CreateBuilder()
  -> UseElevated(bool? requested)
  -> UsePack(Action<Pack>) or UseOptions(Action<Option>)
       -> ldarg Pack/Option
       -> constant, option reference, or supported expression
       -> callvirt Pack/Option::set_Property(value)
       -> repeat
```

The parser locates a high-density initializer and ignores isolated option-like strings. This prevents runtime implementation setters from being mistaken for package configuration.

### Symbolic CIL subset

The bounded evaluator supports literal strings and numeric values, booleans, null, nullable booleans, local loads and stores, compiler-emitted string arrays, official `CloseApplicationInfo` object initializers, option-property getters, string concatenation, `String.Format`, interpolation lowered to supported calls, and branches whose conditions resolve from known values. Every assignment records its defining method and CIL offset.

Unknown calls, reflection, delegates with arbitrary bodies, unsupported object graphs, cyclic control flow, malformed method bodies, and branches depending on runtime state are not executed. `UnresolvedExpressions` retains the property name, reconstructed bounded call expression with literal and option-reference arguments, defining method, and IL offset. Runtime-localized `SetupName`, `MessageOfPage2`, and `MessageOfPage3` calls are informational UI evidence. Unresolved expressions that can change package metadata or installation behavior retain an incomplete diagnostic with the affected manifest fields.

### Option normalization

Legacy Pack and Option names are normalized to the shared public model. The historical `IsCrateAsAutoRun` spelling maps to `IsCreateAsAutoRun`. `OptionValues` contains resolved public values; `OptionEvidence` contains source locations and resolution state. `UnpackingPassword` is always redacted from both.

| Option group | Result evidence |
| --- | --- |
| `AppName`, `DisplayName`, `DisplayVersion`, `Publisher`, `KeyName`, `ExeName`, `DisplayIcon` | package and ARP metadata |
| `UseElevated`, request execution level, path preferences | scope and default installation location |
| `IsCreateRegistryKeys`, `SystemComponent`, `IsUseRegistryPreferX86` | ARP gate, visibility, and registry view |
| shortcut and autorun booleans | `Shortcuts` and `AutorunEntries` |
| firewall, certificate, PATH, ACL, Explorer, delayed-delete booleans | typed system-effect collections |
| overlay extensions, patterns, and handler | `OverlayCleanup` plus unresolved custom-handler evidence |
| `CloseApplications` | resolved official close records or unresolved object evidence |
| language and license options | `SupportedLanguages` and `LicensePolicy` |

### Registry evidence

The parser projects direct `Microsoft.Win32.Registry.SetValue` calls only when key, value name, value, and optional value kind are literal or symbolically resolved. Those writes feed the shared association interpreter. Protocols require a class key with `URL Protocol` and a literal open command. File extensions require a literal extension-to-ProgID relationship.

`RegistryKey` object flows are not equivalent to static `Registry.SetValue` calls. Calls such as `OpenSubKey`, `CreateSubKey`, instance `SetValue`, conditional key selection, or helper wrappers require object-state and control-flow emulation. They remain unresolved and are never converted into incomplete registry writes.

### System-effect ownership

Built-in options can prove intended shortcuts, autorun, PATH changes, firewall allowances, certificate installation, ACL changes, overlay cleanup, Explorer refresh, and delayed deletion. Some effects execute only when elevated. The result records this condition and avoids claiming that a user-mode setup performed the change.

Official `CloseApplicationInfo` initializers expose target, description, window title, graceful-close policy, reboot prompt, forced termination, and timeout. Computed constructors, callbacks, and custom types remain unresolved. Application first-run behavior is outside the setup model and requires installed-state comparison.

### Setup runtime

#### Startup and host behavior

The generated host can configure a single-instance mutex, temporary-path relaunch, requested elevation, logging, DPI awareness, services, localization, theme, pages, and exception handlers. `HostBehavior` reports the resolved mutex and temporary-path fork state. These host settings do not independently prove package scope or unattended behavior.

MicaSetup v1 calls `UseElevated()` unconditionally. MicaSetup v2 accepts a nullable elevation request and also compiles a `RequestExecutionLevel` attribute. The parser uses a resolved `UseElevated` value first and the assembly attribute as supporting evidence. Conflicting or dynamic evidence leaves scope unresolved.

#### Installation phases

```text
start setup
  -> enforce host policy and optional relaunch
  -> choose installation directory
  -> present license and customization UI
  -> close configured applications
  -> open and extract publish.7z
  -> apply optional directory ACL
  -> create shortcuts, autorun, PATH, firewall, and certificates
  -> create uninstaller and ARP state or Uninst.dat
  -> refresh Explorer when configured
  -> optionally launch the application
```

The WPF view model checks free space and target writability before extraction. Selected UI values can change shortcut and autorun behavior. Static configuration therefore establishes defaults and available operations, while VM evidence establishes the concrete route taken by one invocation.

#### Installation paths

v1 chooses Program Files or Program Files (x86) from its x86 preference. v2 can prefer Program Files, Program Files (x86), `%LOCALAPPDATA%\Programs`, or `%APPDATA%`. Dumplings returns manifest-safe environment expressions and never expands a target path using the analyst's account.

Path preference is not payload architecture. `IsUseInstallPathPreferX86` changes the destination convention, while the configured main executable and native sidecars establish architecture.

#### Payload and system operations

The runtime extracts `publish.7z` with an optional configured password. It can grant inherited `FullControl` to `Everyone` and `Users` on the installation directory when elevated and `IsAllowFullFolderSecurity` is enabled. Dumplings reports this as `MicaSetup.Security.PermissiveInstallAcl` because the permission change affects deployment security but does not map to a WinGet field.

Firewall, certificate, registry, and some cleanup operations are elevation-dependent. Overlay cleanup can use literal extensions and patterns or a custom callback. Literal rules are reported; callback effects are opaque.

#### Command-line behavior

`CommandLineHelper` tokenizes arguments introduced by `-`, `--`, or `/` and accepts `=` or `:` values. Parsing a token is not proof that the runtime implements an installation mode. Upstream `/q` and `/a` work remains unfinished in the verified sources, so the parser returns `InstallModes: interactive` and no switches unless the exact fork has separately proven command handling.

Do not infer silent installation from `CommandLineHelper`, from an option key appearing in user strings, or from an application-specific argument. A fork needs source-backed handler evidence and unattended VM validation before its switches can enter a manifest.

#### Dynamic boundary

Generated source can add service registrations, callbacks, network operations, downloads, custom pages, arbitrary file generation, and application launch logic. The parser does not execute those methods. Review source when available. Otherwise compare before-install, after-install, and after-first-run evidence in a VM.

### Uninstaller and ARP

#### Built-in registration gate

The v2 runtime writes its built-in uninstall entry only when `IsCreateRegistryKeys` is enabled and the running process is elevated. A resolved `KeyName` alone does not prove ProductCode.

```text
installation route
+-- elevated && IsCreateRegistryKeys && KeyName is resolved
|   `-- HKLM\Software\Microsoft\Windows\CurrentVersion\Uninstall\<KeyName>
|       +-- DisplayName, DisplayVersion, Publisher
|       +-- DisplayIcon, InstallLocation, UninstallString
|       +-- NoModify=1, NoRepair=1
|       `-- SystemComponent=0|1
`-- otherwise
    `-- <InstallLocation>\Uninst.dat
```

The user route writes `Uninst.dat` and creates no Windows uninstall key. It must not receive installer-level ProductCode or Apps & Features entries from `KeyName`.

#### Registry view and visibility

`IsUseRegistryPreferX86=true` selects `Registry32`; false selects `Registry64`; null uses the process-default view. `SystemComponent=1` keeps the physical HKLM key but hides it from the visible Apps & Features set. The parser retains the registry writes and system-component evidence but does not expose a visible match entry.

A visible built-in entry therefore requires machine scope, enabled registry creation, a resolved non-empty `KeyName`, and `SystemComponent=0`. `WritesAppsAndFeaturesEntry`, `ProductCode`, `AppsAndFeaturesProductCode`, and `AppsAndFeaturesEntries` follow that gate.

#### Values and commands

`DisplayName`, `DisplayVersion`, `Publisher`, and optional `DisplayIcon` come from generated options. `InstallLocation` is the resolved configured root. The uninstaller is `Uninst.exe` by default; modern v2 can select lowercase `uninst.exe` with `IsUninstLower`. `UninstallString` is emitted only when uninstaller creation and a deterministic location are both proven. The parser does not fabricate `QuietUninstallString`.

`IsCreateUninst=false` can leave other installation behavior intact. The absence of a generated uninstaller is returned separately from ARP visibility so authoring can detect a dangling or unusable uninstall entry if custom code registers one.

#### Custom registration

Literal static `Registry.SetValue` calls are independent of the built-in gate. They may create associations or custom uninstall rows. The parser preserves these writes and lets the shared registry interpreter identify complete literal records. Instance `RegistryKey` flows and helper methods remain unresolved because their root, view, key lifetime, and conditional execution are not recoverable from a single call site.

When built-in and custom rows coexist, treat each physical uninstall key as separate evidence. Do not replace the built-in key with assembly GUIDs, application mutex names, payload product names, or first-run registration.

### Pack/Option schemas and generated CIL

MicaSetup v1.0 configures `MicaSetup.Core.Pack` through `UsePack(Action<Pack>)`. Costura keeps the Pack implementation in a managed dependency, but the outer generated initializer contains MemberRef calls to its setters. Later releases configure `MicaSetup.Option` through `UseOptions(Action<Option>)`. MakeMica replaces initializer assignments in source and compiles them into a generated method. The parser finds methods containing a dense set of Pack or Option setter calls without scanning arbitrary strings.

```text
host-builder call chain
Hosting.CreateBuilder()
  -> UseElevated(bool? requested)
  -> UsePack(Action<Pack>) or UseOptions(Action<Option>)
       -> ldarg Pack/Option
       -> constant/reference/string expression
       -> callvirt Option::set_Property(value)
       -> ... repeated assignments
```

The bounded symbolic evaluator supports literal strings, integers, floating-point values, booleans, null, nullable booleans, local loads/stores, compiler-emitted string arrays, option-property getters, string concatenation, string formatting, and resolvable conditional branches. It records the defining method and CIL offset for every option assignment. Array lengths are capped before allocation. Unknown calls, object graphs, cyclic control flow, malformed bodies, and unresolved branches remain explicit evidence and are never executed.

Only a high-density generated initializer contributes configuration values. Legacy Pack property names are normalized to the shared option names consumed by the PowerShell parser. This prevents MicaSetup's own runtime setters from being mistaken for packaged configuration. `UseElevated` is evaluated separately because it lives in the host-builder chain outside the configuration lambda.

The parser also observes direct `Microsoft.Win32.Registry.SetValue` calls whose key, value name, value, and optional value kind are all literal. It does not emulate `RegistryKey` object state or arbitrary custom C#. Unresolved calls produce warnings and require VM validation.

### Scope and ARP runtime

MicaSetup v1 invokes `UseElevated()` unconditionally. MicaSetup v2 permits a nullable elevation request and also compiles a `RequestExecutionLevel` assembly attribute. The parser treats a resolved `UseElevated` value as primary route evidence and the custom attribute as supporting evidence.

During installation, the v2 runtime enters the built-in ARP path only when `Option.Current.IsCreateRegistryKeys && RuntimeHelper.IsElevated`. Otherwise it writes the extracted file catalog to `Uninst.dat`. This means a resolved `KeyName` alone does not prove a `ProductCode`.

```text
install payload
  |
  +-- elevated && IsCreateRegistryKeys
  |     `-- HKLM\Software\Microsoft\Windows\CurrentVersion\Uninstall\<KeyName>
  |           +-- DisplayName, DisplayVersion, Publisher
  |           +-- DisplayIcon, InstallLocation, UninstallString
  |           +-- NoModify=1, NoRepair=1
  |           `-- SystemComponent=0|1
  |
  `-- otherwise
        `-- <InstallLocation>\Uninst.dat
```

`IsUseRegistryPreferX86=true` opens `Registry32`, false opens `Registry64`, and null uses `RegistryView.Default`. `SystemComponent=1` keeps the physical HKLM key but hides it from the visible Apps & Features set. The generated uninstaller is `Uninst.exe` by default; v2 can choose lowercase `uninst.exe`.

### Installation paths

v1 selects Program Files or Program Files (x86) from its x86 preference. v2 can choose Program Files, Program Files (x86), local application data Programs, or roaming application data according to scope and path preferences. Dumplings projects these locations as `%ProgramFiles%`, `%ProgramFiles(x86)%`, `%LOCALAPPDATA%`, or `%APPDATA%` expressions and never expands them on the analysis host.

Path preferences do not prove installed binary architecture. The parser derives architecture from the configured main executable and adjacent native DLLs in `publish.7z`.

### System effects

Compiled options can prove desktop, Start menu, and Quick Launch shortcuts; Start pinning; HKCU autorun and whether the UI lets the user change it; PATH modification; firewall allow rules; certificate installation; close-application records; overlay cleanup extensions and glob patterns; packaged language dictionaries; Explorer refresh; delayed deletion during uninstall; license resource selection; and uninstaller creation. Host-builder calls also expose single-instance mutex and temporary-path relaunch behavior. Some operations are conditional on elevation inside the runtime even when their option is enabled.

When `IsAllowFullFolderSecurity` is enabled, the elevated runtime adds inherited `FullControl` access rules for both `Everyone` and `Users` to the installation directory. The parser returns this under `FolderPermissionChanges` and emits the `MicaSetup.Security.PermissiveInstallAcl` risk diagnostic. The operation does not run in an unelevated process even when the option remains enabled.

Official `CloseApplicationInfo` object initializers are evaluated as bounded symbolic objects. The parser returns target, description, window title, graceful-close behavior, reboot prompt, forced termination policy, and timeout. Computed constructors, callbacks, and unsupported object types remain unresolved and are never instantiated.

MicaSetup permits developers to edit the generated C# and attach custom handlers. Any behavior outside supported option assignments and literal static registry writes is arbitrary managed code. The parser reports the supported static projection and leaves computed custom effects unresolved.

### Command-line behavior

`CommandLineHelper` tokenizes `-`, `--`, and `/` options with `=` or `:` values. Generic tokenization does not prove that a key changes installation behavior. Upstream `/q` and `/a` work is unfinished. The current parser returns only `interactive` and no installer switches. A fork-specific silent route would need separate evidence and parser support.
