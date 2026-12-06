#Requires -Version 7.4
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares BeforeAll variables with It blocks.')]
param ()

Describe 'External families mounted in the Core lifecycle' {
  BeforeAll {
    $repo = (Get-Item (Join-Path $PSScriptRoot '../..')).FullName
    $build = Join-Path $repo 'Utilities/Testing/New-DumplingsPluginStage.ps1'
    $hostStage = & $build -Destination (Join-Path $TestDrive 'host') -Plugin Installer.AdvancedInstaller -IncludeCore
    $null = & (Join-Path $hostStage.FullName 'Import-Plugins.ps1') -Plugin Installer.Toolkit -Runtime
    $optional = & $build -Destination (Join-Path $TestDrive 'external') -Plugin Installer.AdvancedInstaller.InProcess
    $manifest = Join-Path $optional.FullName 'Plugins/Installer.AdvancedInstaller.InProcess/Installer.AdvancedInstaller.InProcess.psd1'
  }

  It 'fails on an unsatisfied service before the family factory can run' {
    $definition = New-InstallerFamilyPluginDefinition -Path $manifest
    { Start-DumplingsPluginRuntime $definition } | Should -Throw '*advanced-installer-msi*'
    { New-InstallerFamilyPluginDefinition $manifest -Binding @{ 'typo' = 'msi' } } | Should -Throw '*Undeclared service binding*'
  }

  It 'mounts a real family from a separate installation and injects the selected provider' {
    $capability = 'advanced-installer-msi'
    $msi = & (Join-Path $hostStage.FullName 'Plugins/Installer.AdvancedInstaller/Runtime.ps1')
    $msi.Id = 'msi'
    $parser = New-InstallerFamilyPluginDefinition $manifest -Binding @{ $capability = 'msi' }
    $runtime = Start-DumplingsPluginRuntime -Plugin $parser, $msi
    try {
      $family = $runtime.Registry.Resolve('installer.family', 'advanced-installer')
      $registry = New-InstallerFamilyRegistry -Plugin $family
      # This suite exercises registration. The family parity suite executes the
      # callbacks in a separate test process so staged native DLLs can be deleted.
      $registry.ByName['AdvancedInstaller'].Id | Should -BeExactly 'advanced-installer'
      $family.Operations['Selected-Msi'] | Should -BeOfType ([scriptblock])
    } finally { $runtime.Dispose() }
    { $runtime.Registry.Resolve('installer.family', 'advanced-installer') } | Should -Throw
  }

  It 'loads the MSI service from the selected root even when another stage exported the same command' {
    Import-Module powershell-yaml -ErrorAction Stop
    Import-Module (Join-Path $repo 'Core/Libraries/PluginPreset.psm1') -ErrorAction Stop
    $preset = Join-Path $TestDrive 'service.yaml'
    Set-Content $preset 'Version: 1', 'Instances:', '  msi-service: { Plugin: Installer.AdvancedInstaller }'
    foreach ($name in 'first', 'second') {
      $root = Join-Path $TestDrive $name
      $service = New-Item -ItemType Directory -Path (Join-Path $root 'Installer.AdvancedInstaller') -Force
      Copy-Item -LiteralPath (Join-Path $hostStage.FullName 'Plugins/Installer.AdvancedInstaller/Runtime.ps1') -Destination $service.FullName
      Set-Content (Join-Path $service.FullName 'Installer.AdvancedInstaller.MsiService.psm1') "function Get-AdvancedInstallerMsiService { throw 'provider from $name' }"
      $Definition = & (Join-Path $service.FullName 'Runtime.ps1')
      $Definition.Id = 'Installer.AdvancedInstaller'
      { Enable-InstallerParserPreset $preset -Catalog @($Definition) } | Should -Throw "*provider from $name*"
    }
  }

  It 'selects Managed through the checkout MSI variant manifest' {
    Import-Module powershell-yaml -ErrorAction Stop
    Import-Module (Join-Path $repo 'Core/Libraries/PluginPreset.psm1') -ErrorAction Stop
    . (Join-Path $repo 'Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1')
    $Fixture = Resolve-DumplingsTestFixturePath (Resolve-DumplingsTestFixtureCatalogPath 'ScreenToGif-2.43.2-x64.msi')
    if (!(Test-Path -LiteralPath $Fixture)) { Set-ItResult -Skipped -Because 'Offline MSI fixture is unavailable.'; return }
    $Preset = Join-Path $TestDrive 'checkout-managed-msi.yaml'
    Set-Content $Preset 'Version: 1', 'Instances:', '  parser: { Plugin: msi, Config: { Reader: Managed } }'
    try {
      $Msi = New-InstallerFamilyPluginDefinition -Path "$repo/Modules/Dumplings.Plugins/Plugins/Installer.MSI.InProcess/Installer.MSI.InProcess.psd1"
      Enable-InstallerParserPreset -Path $Preset -Catalog @($Msi)
      (Get-EnabledInstallerFamilyRegistry).ByName['msi'].Id | Should -BeExactly 'msi'
      $Result = Invoke-InstallerFamilyOperation -Path $Fixture -Family wix -Operation Inspect
      $Result.DiagnosticKind | Should -BeNullOrEmpty
      $Result.Result.DisplayName | Should -BeExactly 'ScreenToGif'
    } finally { Disable-InstallerParserPreset }
  }

  It 'uses the supplied catalog exclusively and preserves the active registry on a bad reload' {
    Import-Module powershell-yaml -ErrorAction Stop
    Import-Module (Join-Path $repo 'Core/Libraries/PluginPreset.psm1') -ErrorAction Stop
    $catalog = @(
      New-InstallerFamilyPluginDefinition -Path $manifest
      @{
        Id = 'Msi.Custom'; Provides = 'advanced-installer-msi'
        Apply = { param($context) $context.Provide('advanced-installer-msi', { throw 'Inspection was not requested.' }) }
      }
    )
    $preset = Join-Path $TestDrive 'catalog.yaml'
    try {
      Set-Content $preset 'Version: 1', 'Instances:', '  local: { Plugin: Msi.Custom }', '  parser: { Plugin: advanced-installer, Bind: { advanced-installer-msi: local } }'
      Enable-InstallerParserPreset -Path $preset -Catalog $catalog
      $original = Get-EnabledInstallerFamilyRegistry
      $original.Plugins.Id | Should -BeExactly 'advanced-installer'

      # The checkout supplies this provider, but the custom catalog does not.
      Set-Content $preset 'Version: 1', 'Instances:', '  local: { Plugin: Installer.MSI }'
      { Enable-InstallerParserPreset $preset -Catalog $catalog } | Should -Throw '*Unknown catalog plugin*'
      [object]::ReferenceEquals($original, (Get-EnabledInstallerFamilyRegistry)) | Should -BeTrue

      Set-Content $preset 'Version: 1', 'Instances:', '  parser: { Plugin: advanced-installer }'
      { Enable-InstallerParserPreset $preset -Catalog $catalog } | Should -Throw '*advanced-installer-msi*'
      [object]::ReferenceEquals($original, (Get-EnabledInstallerFamilyRegistry)) | Should -BeTrue

      # Both instances can be constructed; the family registry rejects duplicate family IDs.
      Set-Content $preset 'Version: 1', 'Instances:', '  local: { Plugin: Msi.Custom }', '  a: { Plugin: advanced-installer }', '  b: { Plugin: advanced-installer }'
      { Enable-InstallerParserPreset $preset -Catalog $catalog } | Should -Throw '*duplicate installer family*'
      [object]::ReferenceEquals($original, (Get-EnabledInstallerFamilyRegistry)) | Should -BeTrue

      Set-Content $preset 'Version: 1', 'Instances: {}'
      Enable-InstallerParserPreset $preset -Catalog $catalog
      (Get-EnabledInstallerFamilyRegistry).Plugins | Should -BeNullOrEmpty
    } finally { Disable-InstallerParserPreset }
  }
}
