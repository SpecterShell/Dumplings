#Requires -Version 7.4
# SPDX-License-Identifier: MIT

Describe 'Complex native installer owner packaging' -Tag Offline -ForEach @{
  OwnerCases = @(
    'Install4j', 'InstallAnywhere', 'InstallBuilder', 'InstallShield', 'MSIX', 'PE',
    'SevenZipSfx', 'Squirrel', 'WinRarSfx', 'Wise'
  ) | ForEach-Object { @{ Id = "Installer.$_" } }
} {
  BeforeAll {
    $Root = (Resolve-Path -LiteralPath "$PSScriptRoot/../..").ProviderPath
    $Ids = $OwnerCases.Id
    $Stage = (& "$Root/Utilities/Testing/New-DumplingsPluginStage.ps1" -Destination "$TestDrive/complex owners" -Plugin $Ids).FullName
    $FileMap = Join-Path $PSScriptRoot 'Support/Get-StoreOwnerFileMap.ps1'
  }

  It 'stages only the declared executable and data files for <Id>' -ForEach $OwnerCases {
    $Module = Join-Path $Stage "Plugins/$Id"
    $Owner = Join-Path $Root "Modules/Dumplings.Plugins/Plugins/$Id"
    $Descriptor = Import-PowerShellDataFile -LiteralPath "$Module/Plugin.psd1"
    $Descriptor.Id | Should -BeExactly $Id
    (& $FileMap $Module -IncludeDevelopment) | Should -BeExactly (& $FileMap $Owner)
    if ($Id -ceq 'Installer.PE') {
      $Descriptor.Dependencies | Should -BeExactly 'Installer.Toolkit'
      $Descriptor.Modules | Should -BeExactly 'Libraries/Infrastructure/PEDependency.psm1'
      $Descriptor.Runtime | Should -BeNullOrEmpty
    } else {
      $Descriptor.Runtime | Should -BeExactly 'Runtime.ps1'
      $Manifest = Import-PowerShellDataFile -LiteralPath "$Module/$Id.psd1"
      $Factory = $Id -ceq 'Installer.InstallShield' ? 'New-InstallShieldFamilyPlugin' : 'New-NativeInstallerFamilyPlugin'
      $Manifest.FunctionsToExport | Should -BeExactly $Factory
    }
  }
}
