#Requires -Version 7.4
# SPDX-License-Identifier: MIT

Describe 'Native installer packaging and runtime boundaries' -Tag Offline -Skip:(-not $IsWindows) {
  BeforeAll {
    $Repo = (Resolve-Path -LiteralPath "$PSScriptRoot/../..").ProviderPath
    $Ids = @('Installer.Burn', 'Installer.ChromiumSetup', 'Installer.DotNetInstaller', 'Installer.IExpress')
    $Built = & "$Repo/Utilities/Testing/New-DumplingsPluginStage.ps1" -Destination "$TestDrive/installer build" -Plugin $Ids
    $Stage = Join-Path $TestDrive 'relocated installer owners'
    [IO.Directory]::Move($Built.FullName, $Stage)
    $Pwsh = Join-Path $PSHOME 'pwsh.exe'
  }

  It 'keeps standalone manifests separate and stores the shared cabinet source in Toolkit' {
    & "$PSScriptRoot/Support/Assert-StoreExport.ps1" -CheckoutStore "$Repo/Modules/Dumplings.Plugins" -Stage $Stage -Plugin $Ids
    $CabinetPath = 'Source/Managed/InstallerInfrastructure/ManagedCabinet.cs'
    Test-Path -LiteralPath "$Stage/Plugins/Installer.Toolkit/$CabinetPath" -PathType Leaf | Should -BeTrue
    foreach ($Id in $Ids) {
      $Owner = Import-PowerShellDataFile -LiteralPath "$Stage/Plugins/$Id/Plugin.psd1"
      $Owner.Runtime | Should -BeExactly 'Runtime.ps1'
      $Manifest = Import-PowerShellDataFile -LiteralPath "$Stage/Plugins/$Id/$Id.psd1"
      $Manifest.PrivateData.DumplingsInstallerPlugin.ContractVersion | Should -Be 1
      Test-Path -LiteralPath "$Stage/Plugins/$Id/$CabinetPath" | Should -BeFalse
    }
  }

  It 'does not recognize packaging as a runtime contract or activate a family in checkout discovery' {
    $Output = & $Pwsh -NoProfile -NonInteractive -WorkingDirectory $TestDrive -Command {
      param ($Repo, $Selection)
      $ErrorActionPreference = 'Stop'
      $Global:DumplingsPreference = @{}
      . "$Repo/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Installer.Toolkit
      Import-Module "$Repo/Core/Libraries/ModuleHooks.psm1"
      $Plan = Get-DumplingsModuleHookPlan -ModuleDirectory @("$Repo/Modules/Dumplings.Plugins/Plugins/Installer.Toolkit")
      foreach ($Id in $Selection.Split(',')) {
        try {
          $null = Import-InstallerFamilyPlugin -Path "$Repo/Modules/Dumplings.Plugins/Plugins/$Id/Plugin.psd1"
          throw 'Packaging was accepted as an installer runtime manifest.'
        } catch {
          if ($_.Exception.Message -notlike '*Invalid installer plugin descriptor*') { throw }
        }
        if (Get-Module -All -Name $Id) { throw "Checkout loaded $Id as a standalone module." }
        if ($Plan.Hooks.Values | ForEach-Object { $_ } | Where-Object { $_ -match "[\\/]$([regex]::Escape($Id))[\\/]" }) {
          throw "Checkout discovered an ambient hook for $Id."
        }
      }
      if ((Get-EnabledInstallerFamilyRegistry).Plugins.Count) { throw 'Checkout enabled a family without a preset.' }
      'checkout isolated'
    } -args $Repo, ($Ids -join ',') 2>&1
    $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
    $Output | Should -Contain 'checkout isolated'
  }

  It 'opens a relocated stage without activation and loads the four explicit standalone manifests' {
    $Output = & $Pwsh -NoProfile -NonInteractive -WorkingDirectory $TestDrive -Command {
      param ($Stage, $Selection)
      $ErrorActionPreference = 'Stop'
      if (@(& "$Stage/Import-Plugins.ps1").Count) { throw 'The stage activated a family on import.' }
      foreach ($Id in $Selection.Split(',')) {
        if (Get-Module -All -Name $Id) { throw "Stage loaded $Id before the caller selected it." }
        $Manifest = "$Stage/Plugins/$Id/$Id.psd1"
        $RuntimeId = (Import-PowerShellDataFile -LiteralPath $Manifest).PrivateData.DumplingsInstallerPlugin.Id
        $Module = Import-Module -Name $Manifest -Scope Local -PassThru
        $Family = & $Module.ExportedCommands['New-NativeInstallerFamilyPlugin']
        if ($Family.Id -cne $RuntimeId -or !$Family.Operations['Inspect']) { throw "Invalid runtime factory for $Id." }
      }
      if (Get-Module -All -Name PackageModule, InstallerBridge, InstallerParsers) { throw 'A checkout bootstrap loaded.' }
      'explicit families verified'
    } -args $Stage, ($Ids -join ',') 2>&1
    $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
    $Output | Should -Contain 'explicit families verified'
  }

  It 'discovers native profile routes for the owner manifests' {
    . "$Repo/Utilities/Testing/performance/InstallerProfile.Common.ps1"
    $Routes = @(Get-InstallerProfileRoutes $Repo)
    foreach ($Id in $Ids + 'Installer.AdvancedInstaller.InProcess') {
      $Route = @($Routes | Where-Object Plugin -CEQ $Id)
      $Route | Should -HaveCount 1
      $Route.Kind | Should -BeExactly 'NativeDescriptor'
      $Route.Recipe | Should -BeExactly (Join-Path $Repo "Modules/Dumplings.Plugins/Plugins/$Id/Plugin.psd1")
    }
  }
}
