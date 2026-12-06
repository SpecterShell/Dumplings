#Requires -Version 7.4

param([string]$BaselineStage)

Describe 'Standalone flat WinGet manifest validation' -Tag Unit {
  BeforeAll {
    $Repo = (Resolve-Path -LiteralPath "$PSScriptRoot/../..").Path
    $Built = & "$Repo/Utilities/Testing/New-DumplingsPluginStage.ps1" -Destination "$TestDrive/manifest build" -Plugin WinGet.Manifest
    $Stage = Join-Path $TestDrive 'relocated manifest installation'
    [IO.Directory]::Move($Built.FullName, $Stage)
    $Script:ManifestStagePlugin = Join-Path $Stage 'Plugins/WinGet.Manifest'

    $Lock = Import-PowerShellDataFile "$Repo/PowerShellModules.psd1"
    $YamlVersion = ($Lock.Modules | Where-Object Name -CEQ 'powershell-yaml').Version
    $Yaml = Get-Module -ListAvailable powershell-yaml | Where-Object Version -EQ ([version]$YamlVersion) | Select-Object -First 1
    if (-not $Yaml) { throw "The offline test requires powershell-yaml $YamlVersion to be provisioned locally." }
    $Dependencies = Join-Path $TestDrive 'external modules'
    $YamlModule = New-Item -ItemType Directory -Path (Join-Path $Dependencies "powershell-yaml/$YamlVersion")
    Get-ChildItem -LiteralPath $Yaml.ModuleBase -Force | Copy-Item -Destination $YamlModule.FullName -Recurse

    $Fixtures = Join-Path $TestDrive 'validation fixtures'
    $null = New-Item -ItemType Directory -Path "$Fixtures/valid", "$Fixtures/invalid"
    $Version = @'
# yaml-language-server: $schema=https://aka.ms/winget-manifest.version.1.28.0.schema.json
PackageIdentifier: Test.StagedManifest
PackageVersion: 1.2.3
DefaultLocale: en-US
ManifestType: version
ManifestVersion: 1.28.0
'@
    $Locale = @'
# yaml-language-server: $schema=https://aka.ms/winget-manifest.defaultLocale.1.28.0.schema.json
PackageIdentifier: Test.StagedManifest
PackageVersion: 1.2.3
PackageLocale: en-US
Publisher: Test Publisher
PackageName: Test Package
License: MIT
ShortDescription: Test manifest validation.
ManifestType: defaultLocale
ManifestVersion: 1.28.0
'@
    $Installer = @'
# yaml-language-server: $schema=https://aka.ms/winget-manifest.installer.1.28.0.schema.json
PackageIdentifier: Test.StagedManifest
PackageVersion: 1.2.3
InstallerType: msi
Installers:
- Architecture: x64
  InstallerUrl: https://example.test/setup.msi
  InstallerSha256: AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
  InstallerSwitches:
    Custom: ALLUSERS=1
  AppsAndFeaturesEntries:
  - DisplayName: Test Package
    Publisher: Test Publisher Inc.
ManifestType: installer
ManifestVersion: 1.28.0
'@
    foreach ($Case in 'valid', 'invalid') {
      Set-Content -LiteralPath "$Fixtures/$Case/Test.StagedManifest.yaml" -Value $Version
      Set-Content -LiteralPath "$Fixtures/$Case/Test.StagedManifest.locale.en-US.yaml" -Value $Locale
    }
    Set-Content -LiteralPath "$Fixtures/valid/Test.StagedManifest.installer.yaml" -Value $Installer
    Set-Content -LiteralPath "$Fixtures/invalid/Test.StagedManifest.installer.yaml" -Value $Installer.Replace('ALLUSERS=1', 'TRANSFORMS=sample.mst')
    Set-Content -LiteralPath "$Fixtures/duplicate.yaml" -Value 'PackageIdentifier: Test.First', 'PackageIdentifier: Test.Second'

    $Probe = Join-Path $TestDrive 'Invoke-ValidationProbe.ps1'
    Copy-Item -LiteralPath "$PSScriptRoot/WinGet.Manifest/Invoke-ValidationProbe.ps1" -Destination $Probe

    function Get-ValidationProbeResult ([string]$InstallationRoot, [switch]$UseSource, [switch]$Concurrent, [switch]$ImportContract) {
      $Output = & (Join-Path $PSHOME 'pwsh') -NoProfile -NonInteractive -File $Probe -InstallationRoot $InstallationRoot -DependencyRoot $Dependencies -FixtureRoot $Fixtures -UseSource:$UseSource -Concurrent:$Concurrent -ImportContract:$ImportContract -ManifestVersion '1.12.0' 2>&1
      $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
      $Output | ConvertFrom-Json -AsHashtable
    }
  }

  It 'stages the manifest dependency closure with its original sources, schemas, and notices' {
    $Ids = @('Data.Conversion', 'Data.Versioning', 'Data.YamlSchema', 'Installer.Toolkit', 'WinGet.Manifest')
    (Get-ChildItem -LiteralPath "$Stage/Plugins" -Directory | Sort-Object Name).Name | Should -Be $Ids
    @(Get-ChildItem -LiteralPath "$Stage/Plugins" -Filter 'WinGetMatching.psm1' -File -Recurse) | Should -HaveCount 0
    Test-Path -LiteralPath "$Script:ManifestStagePlugin/Assets/Data/Configuration.psd1" | Should -BeTrue
    $FileMap = Join-Path $PSScriptRoot 'Support/Get-StoreOwnerFileMap.ps1'
    foreach ($Id in $Ids) {
      (& $FileMap "$Stage/Plugins/$Id" -IncludeDevelopment) |
        Should -BeExactly (& $FileMap "$Repo/Modules/Dumplings.Plugins/Plugins/$Id")
    }
  }

  It 'validates physical manifests and models in a clean process with diagnostic parity' {
    $SourceResult = Get-ValidationProbeResult -InstallationRoot "$Repo/Modules/Dumplings.Plugins" -UseSource
    $Staged = Get-ValidationProbeResult -InstallationRoot $Stage
    $Baseline = if ($BaselineStage) { Get-ValidationProbeResult -InstallationRoot $BaselineStage }

    $Staged.YamlVersion | Should -BeExactly $YamlVersion
    $Staged.HasInstalledMatcher | Should -BeFalse
    $Staged.PassedStrict | Should -BeTrue
    $Staged.AuthoredHasArp | Should -BeTrue
    $Staged.NormalizedHasArp | Should -BeFalse
    $Staged.EffectiveSilent | Should -BeExactly '/quiet /norestart'

    $DomainModules = @($Staged.LoadedModules | Where-Object Path -CNE (Join-Path $Stage 'PluginLayout.psm1'))
    $Toolkit = Import-PowerShellDataFile -LiteralPath "$Stage/Plugins/Installer.Toolkit/Plugin.psd1"
    $ToolkitModules = @($Toolkit.Modules | ForEach-Object { [IO.Path]::GetFileNameWithoutExtension($_) })
    $ExpectedModules = $ToolkitModules + @(
      'Data.Conversion', 'powershell-yaml', 'WinGetManifestModel', 'WinGetManifestNormalization',
      'WinGetManifestSchema', 'WinGetManifestSerialization', 'WinGetManifestValidation', 'YamlSchema'
    )
    ($DomainModules.Name | Sort-Object -Unique) | Should -BeExactly ($ExpectedModules | Sort-Object)
    foreach ($Module in $DomainModules) {
      $ModuleRoot = $Module.Name -ceq 'powershell-yaml' ? $YamlModule.FullName : (Join-Path $Stage 'Plugins')
      [IO.Path]::GetRelativePath($ModuleRoot, $Module.Path) | Should -Not -Match '^(\.\.(?:[\\/]|$)|[A-Za-z]:)'
    }

    $Staged.Cases.Valid.IsValid | Should -BeTrue
    $Staged.Cases.Model.IsValid | Should -BeTrue
    $Staged.Cases.Invalid.IsValid | Should -BeFalse
    $Staged.Cases.Invalid.Diagnostics.Id | Should -Contain 'BlockedMsiProperty'
    $Staged.Cases.Duplicate.IsValid | Should -BeFalse
    $Staged.Cases.Duplicate.Diagnostics.Id | Should -Contain 'FieldDuplicate'
    $Staged.Cases.Duplicate.Diagnostics.Line | Should -Contain 2
    foreach ($Case in $Staged.Cases.Keys) {
      $Actual = $Staged.Cases[$Case] | ConvertTo-Json -Depth 12 -Compress
      $Actual | Should -BeExactly ($SourceResult.Cases[$Case] | ConvertTo-Json -Depth 12 -Compress)
      if ($Baseline) { $Actual | Should -BeExactly ($Baseline.Cases[$Case] | ConvertTo-Json -Depth 12 -Compress) }
    }
  }

  It 'preserves caller variables and schema defaults through <Layout> load and reload' -ForEach @(
    @{ Layout = 'standalone'; Source = $true }
    @{ Layout = 'staged'; Source = $false }
  ) {
    $Root = $Source ? "$Repo/Modules/Dumplings.Plugins" : $Stage
    $ProbeResult = Get-ValidationProbeResult -InstallationRoot $Root -UseSource:$Source -ImportContract
    $Checks = $ProbeResult.Checks
    $Checks.Pass | Should -Be @('load', 'repeat', 'reload')
    foreach ($Check in $Checks) {
      $Check.CallerVersion | Should -BeExactly '1.12.0'
      $Check.CallerUrl | Should -BeExactly 'caller-url'
      $Check.CallerDirect | Should -BeExactly 'caller-direct-url'
      $Check.DefaultSchema | Should -BeExactly 'https://aka.ms/winget-manifest.version.1.28.0.schema.json'
      $Check.ExplicitSchema | Should -BeExactly 'https://aka.ms/winget-manifest.version.1.12.0.schema.json'
      $Check.Exports | Should -Be @('Get-WinGetAuthoringManifestVersion', 'Get-WinGetManifestSchema', 'Get-WinGetManifestSchemaPath', 'Get-WinGetManifestSchemaUrl', 'Resolve-WinGetManifestSchemaVersion')
      $Check.VariableCount | Should -Be 0
    }
    $ProbeResult.Configured | Should -BeExactly 'https://aka.ms/winget-manifest.version.1.12.0.schema.json'
    $ProbeResult.Explicit | Should -BeExactly '1.28.0'
    $ProbeResult.ConfiguredAfterExplicit | Should -BeExactly '1.12.0'
  }

  It 'loads the version type exactly once from two concurrent cold thread jobs' {
    $Staged = Get-ValidationProbeResult -InstallationRoot $Stage -Concurrent
    $Staged.ValidResults | Should -Be 2
    $Staged.SharedType | Should -BeTrue
    $Staged.VersionTypeCount | Should -Be 1
    $Staged.SchemaContracts | Should -Be 2
  }
}
