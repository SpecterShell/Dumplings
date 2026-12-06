#Requires -Version 7.4
# SPDX-License-Identifier: MIT

BeforeDiscovery {
  $Script:NativeOwnerCases = @(
    'ActualInstaller', 'AKInstaller', 'AstrumInstallWizard', 'CreateInstall', 'DellUpdatePackage',
    'DeployMaster', 'InstallAware', 'InstallForge', 'InstallMate', 'Kachina',
    'MicaSetup', 'PaquetBuilder', 'QSetup', 'TigerSetup', 'ZeroInstall'
  ) | ForEach-Object { @{ Id = 'Installer.' + $_ } }
}

Describe 'Simple native installer owner packaging' -ForEach @{ NativeOwnerCases = $Script:NativeOwnerCases } -Tag Offline -Skip:(-not $IsWindows) {
  BeforeAll {
    $Root = (Resolve-Path -LiteralPath "$PSScriptRoot/../..").ProviderPath
    $Ids = @($NativeOwnerCases | ForEach-Object { $_.Id })
    $Built = & "$Root/Utilities/Testing/New-DumplingsPluginStage.ps1" -Destination "$TestDrive/assembled owners" -Plugin $Ids
    $Stage = Join-Path $TestDrive 'relocated native owners'
    [IO.Directory]::Move($Built.FullName, $Stage)
    $Pwsh = Join-Path $PSHOME 'pwsh.exe'
    $FileMap = Join-Path $PSScriptRoot 'Support/Get-StoreOwnerFileMap.ps1'
  }

  It 'stages only the declared runtime and data for <Id>' -ForEach $Script:NativeOwnerCases {
    $Module = Join-Path $Stage "Plugins/$Id"
    $Descriptor = Import-PowerShellDataFile -LiteralPath "$Module/Plugin.psd1"
    $Descriptor.Runtime | Should -BeExactly 'Runtime.ps1'
    $Descriptor.Dependencies | Should -Contain 'Installer.Toolkit'
    $Descriptor.Hooks | Should -BeNullOrEmpty
    (& $FileMap $Module -IncludeDevelopment) |
      Should -BeExactly (& $FileMap "$Root/Modules/Dumplings.Plugins/Plugins/$Id")
    (Import-PowerShellDataFile -LiteralPath "$Module/$Id.psd1").PrivateData.DumplingsInstallerPlugin.ContractVersion | Should -Be 1
    Test-Path -LiteralPath "$Module/LICENSE" -PathType Leaf | Should -BeTrue
    Test-Path -LiteralPath "$Module/NOTICE" -PathType Leaf | Should -BeTrue
  }

  It 'does not activate the owners on checkout or stage import, but accepts explicitly loaded family manifests' {
    & "$PSScriptRoot/Support/Assert-StoreExport.ps1" -CheckoutStore "$Root/Modules/Dumplings.Plugins" -Stage $Stage -Plugin $Ids
    $Output = & $Pwsh -NoProfile -NonInteractive -WorkingDirectory $TestDrive -Command {
      param($Stage, $Selection)
      $ErrorActionPreference = 'Stop'
      if (@(& "$Stage/Import-Plugins.ps1").Count -or (Get-EnabledInstallerFamilyRegistry).Plugins.Count) {
        throw 'Stage import activated an optional installer family.'
      }
      $Ids = $Selection.Split(',')
      if (Get-Module -All -Name $Ids) { throw 'Stage import loaded a standalone module.' }
      $Families = @(foreach ($Id in $Ids) {
          Import-InstallerFamilyPlugin -Path "$Stage/Plugins/$Id/$Id.psd1"
        })
      $Registry = New-InstallerFamilyRegistry -Plugin $Families
      if ($Registry.Plugins.Count -ne $Ids.Count) { throw 'A standalone manifest did not register exactly one family.' }
      if (Get-Module -All -Name PackageModule, InstallerParsers, InstallerBridge) { throw 'An unrelated host was loaded.' }
      'relocated manifests only'
    } -args $Stage, ($Ids -join ',') 2>&1
    $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
    $Output | Should -Contain 'relocated manifests only'

    $Output = & $Pwsh -NoProfile -NonInteractive -WorkingDirectory $TestDrive -Command {
      param($Root, $Selection)
      $ErrorActionPreference = 'Stop'
      $Global:DumplingsPreference = @{}
      . "$Root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Installer.Toolkit
      Import-Module "$Root/Core/Libraries/ModuleHooks.psm1"
      $Plan = Get-DumplingsModuleHookPlan -ModuleDirectory @("$Root/Modules/Dumplings.Plugins/Plugins/Installer.Toolkit")
      $Ids = $Selection.Split(',')
      foreach ($Id in $Ids) {
        try {
          $null = New-InstallerFamilyPluginDefinition -Path "$Root/Modules/Dumplings.Plugins/Plugins/$Id/Plugin.psd1"
          throw 'Packaging was accepted as a runtime descriptor.'
        } catch {
          if ($_.Exception.Message -notlike '*Invalid installer plugin descriptor*') { throw }
        }
        $Hooks = $Plan.Hooks.Values | ForEach-Object { $_ } | Where-Object { $_ -match "[\\/]$([regex]::Escape($Id))[\\/]" }
        if ($Hooks) { throw "Checkout discovered an ambient hook for $Id." }
      }
      if ((Get-EnabledInstallerFamilyRegistry).Plugins.Count -or (Get-Module -All -Name $Ids)) {
        throw 'Checkout enabled a family without a preset.'
      }
      'checkout isolated'
    } -args $Root, ($Ids -join ',') 2>&1
    $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
    $Output | Should -Contain 'checkout isolated'
  }
}
