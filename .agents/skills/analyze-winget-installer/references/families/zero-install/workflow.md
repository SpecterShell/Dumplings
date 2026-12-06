# Zero Install workflow

## When to use

Use `InstallerType: exe` with `# Zero Install` for a managed Zero Install bootstrapper bound to an application feed. A generic `0install.exe` or `zero-install.exe` launcher does not establish target-application identity or ARP behavior.

## Detection

Use `Test-ZeroInstallInstaller` or the analyzer's confirmed family result. Detection requires supported bootstrapper CLR types and configuration evidence, with a separate historical generic-launcher route. Product strings and command-line markers are hints only.

## Static analysis

Select `Installer.ZeroInstall`. [Zero Install internals](../../internals/zero-install/overview.md) owns configuration generations, runtime feature gates, feed records, and offline extraction contracts.

```powershell
$Info = Get-ZeroInstallInfo -Path $InstallerPath
$Info | Select-Object FormatGeneration, RuntimeVersion, ConfigurationSource, AppUri, IntegrationConfigured, ProductCode, Scope, SupportedScopes, InstallModes, InstallerSwitches, Diagnostics, UnresolvedFields
```

Reuse the result without reparsing with individual readers. Analyze shipped sidecars beside the EXE: historical appSettings can override fixed-line configuration, and a same-basename INI can replace embedded INI configuration. Check `ConfigurationSource`, `EmbeddedBootstrapConfig`, and `BootstrapConfig` before choosing the target.

### Supply feed evidence explicitly

The parser does not retrieve feeds. Fetch the configured `AppUri` in the caller and pass the raw XML. Use [response decoding](../../../../use-dumplings-functions/references/networking.md) when encoding or BOM handling matters.

```powershell
$FeedContent = Invoke-WebRequest -Uri $Info.AppUri | Read-ResponseContent
$Info = Get-ZeroInstallInfo -Path $InstallerPath -FeedContent $FeedContent
$Info.FeedInfo.ApplicableImplementations | Select-Object Id, Version, Architecture, Commands, RetrievalMethods
$Info.IntegrationSelection
```

`Applicable*` collections filter runtime-version conditions. They do not run the solver or choose an implementation. Available feed protocols and extensions are not proof of registration. Use top-level association projections only when the configured integration selection resolves them, then check first-run changes in the VM.

### Inspect embedded or local content

```powershell
$Files = Expand-ZeroInstallInstaller -Path $InstallerPath -DestinationPath $Destination -CollisionAction Rename
$Info = Get-ZeroInstallInfo -Path $InstallerPath -FeedContent $FeedContent -ContentDirectoryPath $ContentDirectory
```

Omitting `-Name` exports supported embedded content. An explicitly supplied content directory supplements that evidence. `-ExpandImplementationArchives` exposes raw implementation files but does not verify their manifest digest or apply a feed recipe. For verified materialization of an explicitly selected implementation from local inputs, use the [offline implementation procedure](../../internals/zero-install/parser-implementation.md). Do not disable digest checking for authoring, and do not interpret extraction success as a solver or trust decision.

## Manifest shape

Zero Install is a generic EXE type to WinGet, so its non-default modes and switches must be explicit. Do not start from a current-version template and apply it to historical media. Obtain the artifact-specific projection from `Get-WinGetInstallerAnalysis`.

A current GUI application bootstrapper with configured integration and a customizable store path can produce user and machine variants:

```yaml
Installers:
- Architecture: x64
  InstallerType: exe # Zero Install
  Scope: user
  InstallModes:
  - interactive
  - silent
  - silentWithProgress
  InstallerSwitches:
    Silent: --verysilent
    SilentWithProgress: --silent
    InstallLocation: --store-path="<INSTALLPATH>"
  UpgradeBehavior: install
  ProductCode: https%3a##example.com#feeds#product.xml
  InstallerUrl: https://example.com/ProductSetup.exe
  InstallerSha256: <SHA256>
- Architecture: x64
  InstallerType: exe # Zero Install
  Scope: machine
  InstallModes:
  - interactive
  - silent
  - silentWithProgress
  InstallerSwitches:
    Silent: --verysilent
    SilentWithProgress: --silent
    InstallLocation: --store-path="<INSTALLPATH>"
    Custom: --machine
  UpgradeBehavior: install
  ProductCode: https%3a##example.com#feeds#product.xml
  InstallerUrl: https://example.com/ProductSetup.exe
  InstallerSha256: <SHA256>
```

Omit `InstallLocation` when the parser does not return it. Omit the machine variant when `SupportsDualScope` is false. A historical GUI release that supports only progress-visible silent installation lists `interactive` and `silentWithProgress` and sets only `InstallerSwitches.SilentWithProgress`.

## WinGet defaults and overrides

WinGet has no Zero Install defaults for generic `exe`. Use the artifact's `InstallModes`, `InstallerSwitches`, and `ScopeSwitches`; the runtime version can change which routes exist even when the configuration layout is unchanged.

Application-bound bootstrappers before 2.23.0 have no source-backed silent mode. GUI `--silent` retains progress UI, while supported `--verysilent` routes suppress it. Historical generic-launcher silent aliases install the runtime itself and do not establish silent installation of a target application. A launcher without a bound `AppUri` remains unsuitable as a package-specific silent-install template.

Only include the quoted store-path switch when the artifact returns it. A configurable store is distinct from a normal application installation directory. Follow the [shared defaults and return-code rules](../../../../author-winget-manifest/references/manifest/defaults-and-return-codes.md) for field placement.

## Apps & Features

`AppUri` alone does not prove an uninstall entry. Check `IntegrationConfigured` and `WritesAppsAndFeaturesEntry`. Run-only configurations can expose an uninstall-key candidate without returning authoritative ProductCode, scope, or ARP entries.

For supported integration routes, use the returned ProductCode; do not derive one from a feed filename or implementation digest. Runtime generations differ in ARP name suffix, publisher, and modify-command behavior. Application integration does not supply `DisplayVersion`; do not substitute the bootstrapper PE version or a solver candidate. Uninstall executable paths depend on runtime deployment state.

Follow [Apps & Features authoring](../../../../author-winget-manifest/references/manifest/apps-and-features.md) when deciding which returned differences need manifest entries.

## Scope and architecture

Default integration scope is user. Use a machine variant only when `SupportsDualScope` and its scope switch prove the route. A compiled `--machine` integration argument can fix the artifact to machine scope. Target architecture comes from the applicable implementation and its payload (ignore the AnyCPU bootstrapper).

## VM validation

Complete the [VM validation workflow](../../workflows/vm-validation.md) for every authored scope. Distinguish `--silent` from `--verysilent`, check that unattended setup does not launch the target, capture final ARP registration, and launch normally to capture first-run associations. Validate the feed and bootstrapper together because either can change independently. Solver selection, trust prompts, runtime prerequisites, and network availability remain dynamic checks.

## Known examples

`DeepL.DeepL` demonstrates an application-bound GUI bootstrapper, user and machine integration, a customizable store path, and feed-provided `deepl` protocol evidence.
