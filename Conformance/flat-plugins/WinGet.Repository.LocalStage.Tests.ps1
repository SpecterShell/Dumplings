#Requires -Version 7.6
# SPDX-License-Identifier: MIT

Describe 'Local manifest repository service' -Tag Offline {
  BeforeAll {
    $Repo = (Get-Item -LiteralPath "$PSScriptRoot/../..").FullName
    $Built = & "$Repo/Utilities/Testing/New-DumplingsPluginStage.ps1" `
      -Destination (Join-Path $TestDrive 'assembled') -Plugin WinGet.Repository.Local, WinGet.Manifest -IncludeCore
    $Stage = Join-Path $TestDrive 'relocated repository service'
    [IO.Directory]::Move($Built.FullName, $Stage)
    $null = & "$Stage/Import-Plugins.ps1" -Runtime
    $Root = Join-Path $TestDrive 'reference repo [literal]'
    foreach ($Version in '1.9.0', '1.10.0') {
      $Path = [IO.Directory]::CreateDirectory((Join-Path $Root "c/Contoso/Staged/$Version")).FullName
      [IO.File]::WriteAllText((Join-Path $Path 'Contoso.Staged.yaml'), @"
PackageIdentifier: Contoso.Staged
PackageVersion: $Version
DefaultLocale: en-US
ManifestType: version
ManifestVersion: 1.10.0
"@)
      [IO.File]::WriteAllText((Join-Path $Path 'Contoso.Staged.locale.en-US.yaml'), @"
PackageIdentifier: Contoso.Staged
PackageVersion: $Version
PackageLocale: en-US
Publisher: Contoso
PackageName: Staged
License: MIT
ShortDescription: Offline test.
ManifestType: defaultLocale
ManifestVersion: 1.10.0
"@)
      [IO.File]::WriteAllText((Join-Path $Path 'Contoso.Staged.installer.yaml'), @"
PackageIdentifier: Contoso.Staged
PackageVersion: $Version
InstallerType: portable
Installers:
- Architecture: x64
  InstallerUrl: https://example.invalid/staged-$Version.exe
  InstallerSha256: $('A' * 64)
ManifestType: installer
ManifestVersion: 1.10.0
"@)
    }

    function New-ManifestConsumer([string]$Provider) {
      @{
        Id = 'ManifestConsumer'; Requires = @{ 'winget.repository.read' = $Provider }
        Provides = @('conformance.manifest')
        Apply    = {
          param($Context, $Config)
          $Repository = $Context.Services['winget.repository.read']
          $Listing = $Repository.GetVersions('Contoso.Staged')
          if ($Listing.Status -cne 'Found') { throw "Unexpected version listing status: $($Listing.Status)" }
          $Read = $Repository.ReadManifests('Contoso.Staged', $Listing.Versions[-1], $Listing.Snapshot)
          if ($Read.Status -cne 'Found') { throw "Unexpected manifest read status: $($Read.Status)" }
          $Manifest = $Read.Documents | ConvertFrom-WinGetManifestYaml
          $Context.Provide('conformance.manifest', @{ Repository = $Repository; Versions = $Listing.Versions; Manifest = $Manifest })
        }
      }
    }
  }

  It 'injects a read-only repository from a relocated stage and disposes it without removing its files' {
    (Get-Command New-WinGetLocalRepositoryDefinition).Module.Path |
      Should -BeExactly (Join-Path $Stage 'Plugins/WinGet.Repository.Local/Libraries/WinGet/WinGetLocalManifestRepository.psm1')
    Get-Module -All -Name PackageModule, WinGetSubmission | Should -BeNullOrEmpty
    (Get-Command -Name Get-WinGetLocalPackageVersion -ListImported -ErrorAction Stop).Module.Path |
      Should -BeExactly (Join-Path $Stage 'Plugins/WinGet.Repository/Libraries/WinGet/WinGetLocalRepo.psm1')
    $Hashes = @(Get-ChildItem -LiteralPath $Root -File -Recurse | Get-FileHash).Hash
    $Hashes | Should -HaveCount 6
    $Runtime = Start-DumplingsPluginRuntime -Plugin @(
      (New-ManifestConsumer 'WinGet.Repository.Local'), (New-WinGetLocalRepositoryDefinition -Path $Root -ManifestPath '')
    )
    try {
      $Result = $Runtime.Registry.Resolve('conformance.manifest', 'ManifestConsumer')
      $Repository = $Result.Repository
      $Repository | Should -BeOfType ([IDisposable])
      $Result.Versions | Should -Be @('1.9.0', '1.10.0')
      $Result.Manifest.PackageVersion | Should -BeExactly '1.10.0'
      $Result.Manifest.Installers[0].InstallerUrl | Should -BeExactly 'https://example.invalid/staged-1.10.0.exe'
      $Repository.GetVersions('Contoso.Missing').Status | Should -BeExactly 'PackageNotFound'
      $Listing = $Repository.GetVersions('Contoso.Staged')
      { $Repository.ReadManifests('Contoso.Staged', '..') } | Should -Throw '*version directory name*'
      { $Repository.ReadManifests('Contoso.Staged', '.. ') } | Should -Throw '*version directory name*'
      { $Repository.ReadManifests('Contoso.Staged', '1.10.0.') } | Should -Throw '*version directory name*'
      $Repository.ReadManifests('Contoso.Staged', '9.9', $Listing.Snapshot).Status | Should -BeExactly 'VersionNotFound'
    } finally { $Runtime.Dispose() }
    { $Repository.GetVersions('Contoso.Staged') } | Should -Throw '*disposed*'
    { $Repository.ReadManifests('Contoso.Staged', '1.10.0') } | Should -Throw '*disposed*'
    @(Get-ChildItem -LiteralPath $Root -File -Recurse | Get-FileHash).Hash | Should -Be $Hashes
  }

  It 'uses a YAML patch to rebind the same consumer to an in-memory repository' {
    (Get-Command Read-DumplingsPluginPreset -ErrorAction Stop).Module.Path |
      Should -BeExactly (Join-Path $Stage 'Core/Libraries/PluginPreset.psm1')
    $Documents = Read-WinGetManifest -Path (Join-Path $Root 'c/Contoso/Staged/1.9.0') | ConvertTo-WinGetManifestYaml
    $Substitute = [pscustomobject]@{ Documents = $Documents }
    $Substitute | Add-Member ScriptMethod GetVersions { param($PackageIdentifier) @{ Status = 'Found'; Versions = @('1.9.0'); Snapshot = $null } }
    $Substitute | Add-Member ScriptMethod ReadManifests { param($PackageIdentifier, $Version, $Snapshot) @{ Status = 'Found'; Documents = $this.Documents } }
    $Other = @{
      Id = 'Repository.Substitute'; Provides = @('winget.repository.read')
      Apply = { param($Context, $Config) $Context.Provide('winget.repository.read', $Substitute) }.GetNewClosure()
    }
    $Catalog = @(
      (New-ManifestConsumer 'WinGet.Repository.Local'), (New-WinGetLocalRepositoryDefinition), $Other
    )
    $Preset = Join-Path $TestDrive 'base.yaml'
    [IO.File]::WriteAllText($Preset, @"
- id: reader
  name: ManifestConsumer
  bind:
    winget.repository.read: disk
- id: disk
  name: WinGet.Repository.Local
  config:
    Path: '$($Root.Replace("'", "''"))'
    ManifestPath: ''
- id: memory
  name: Repository.Substitute
  disabled: true
"@)
    $Patch = Join-Path $TestDrive 'use-memory.yaml'
    [IO.File]::WriteAllText($Patch, @'
- id: memory
  disabled: false
- id: reader
  bind:
    winget.repository.read: memory
'@)
    $Definitions = @(Read-DumplingsPluginPreset -Path $Preset -Catalog $Catalog)
    $Runtime = Start-DumplingsPluginRuntime -Plugin $Definitions
    try {
      $Result = $Runtime.Registry.Resolve('conformance.manifest', 'reader')
      $Result.Manifest.PackageVersion | Should -BeExactly '1.10.0'
      $Result.Manifest.Installers[0].InstallerUrl | Should -BeExactly 'https://example.invalid/staged-1.10.0.exe'
    } finally { $Runtime.Dispose() }

    $Definitions = @(Read-DumplingsPluginPreset -Path $Preset -PatchPath $Patch -Catalog $Catalog)
    $Runtime = Start-DumplingsPluginRuntime -Plugin $Definitions
    try {
      $Result = $Runtime.Registry.Resolve('conformance.manifest', 'reader')
      [object]::ReferenceEquals($Result.Repository, $Substitute) | Should -BeTrue
      $Runtime.Registry.Resolve('winget.repository.read', 'disk') | Should -BeOfType ([IDisposable])
      $Result.Manifest.PackageVersion | Should -BeExactly '1.9.0'
      $Result.Manifest.Installers[0].InstallerUrl | Should -BeExactly 'https://example.invalid/staged-1.9.0.exe'
    } finally { $Runtime.Dispose() }
  }

  It 'disposes the repository when a dependent fails to activate' {
    $Witness = @{}
    $Broken = @{
      Id = 'BrokenConsumer'; Requires = @{ 'winget.repository.read' = 'Repository.ForRollback' }
      Apply = {
        param($Context, $Config)
        $Witness.Repository = $Context.Services['winget.repository.read']
        throw 'consumer activation failed'
      }.GetNewClosure()
    }
    $Provider = New-WinGetLocalRepositoryDefinition -Id 'Repository.ForRollback' -Path $Root -ManifestPath ''
    { Start-DumplingsPluginRuntime -Plugin @($Broken, $Provider) } | Should -Throw '*consumer activation failed*'
    $Witness.Repository | Should -BeOfType ([IDisposable])
    { $Witness.Repository.GetVersions('Contoso.Staged') } | Should -Throw '*disposed*'
  }

  It 'resolves a relative Path against BasePath and rejects ManifestPath traversal' {
    $Provider = New-WinGetLocalRepositoryDefinition -BasePath $TestDrive -Path 'reference repo [literal]' -ManifestPath ''
    $Runtime = Start-DumplingsPluginRuntime -Plugin $Provider
    try {
      $Reader = $Runtime.Registry.Resolve('winget.repository.read', 'WinGet.Repository.Local')
      $Reader.GetVersions('Contoso.Staged').Versions | Should -Be @('1.9.0', '1.10.0')
    } finally { $Runtime.Dispose() }

    $Bad = New-WinGetLocalRepositoryDefinition -BasePath $TestDrive -Path 'reference repo [literal]' -ManifestPath '../escape'
    { Start-DumplingsPluginRuntime -Plugin $Bad } | Should -Throw '*traversal*'
  }
}
