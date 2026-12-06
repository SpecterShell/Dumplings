#Requires -Version 7.4
# SPDX-License-Identifier: MIT

Describe 'Bridge packaging and optional parser isolation' -Tag Offline -Skip:(-not $IsWindows) {
  BeforeAll {
    $Repo = (Resolve-Path -LiteralPath "$PSScriptRoot/../..").ProviderPath
    $Package = Join-Path $Repo 'Modules/Dumplings.Plugins'
    $FacadeIds = 'Installer.AdvancedInstaller', 'Installer.Inno', 'Installer.NSIS', 'Installer.ParserBridge',
    'Installer.QtInstallerFramework', 'Installer.SetupFactory'
    $OptionalIds = 'Installer.Inno.InProcess', 'Installer.NSIS.InProcess', 'Installer.QtInstallerFramework.InProcess', 'Installer.SetupFactory.InProcess'
    $Owners = $FacadeIds + $OptionalIds
    $Built = & "$Repo/Utilities/Testing/New-DumplingsPluginStage.ps1" -Destination "$TestDrive/build" -Plugin $Owners -IncludeCore
    $Stage = Join-Path $TestDrive 'relocated bridge stage'
    [IO.Directory]::Move($Built.FullName, $Stage)
    Import-Module "$Stage/PluginLayout.psm1"
    $Layout = Read-DumplingsPluginStore -Path $Stage
    $Pwsh = Join-Path $PSHOME 'pwsh.exe'
    $Preset = Join-Path $TestDrive 'select-inno.yaml'
    @'
Version: 1
Instances:
  inno: { Plugin: inno }
  nsis: { Plugin: nsis, Enabled: false }
  qt: { Plugin: qt-installer-framework, Enabled: false }
  setup: { Plugin: setup-factory, Enabled: false }
'@ | Set-Content -LiteralPath $Preset
  }

  It 'exports the facade command modules and opt-in runtime declarations unchanged' {
    & "$PSScriptRoot/Support/Assert-StoreExport.ps1" -CheckoutStore $Package -Stage $Stage -Plugin $Owners
    foreach ($Id in $FacadeIds) {
      $Layout.Plugins[$Id].Modules.Count | Should -BeGreaterThan 0
    }
    foreach ($Id in $OptionalIds) {
      $Layout.Plugins[$Id].Modules | Should -BeNullOrEmpty
      $Layout.Plugins[$Id].Runtime | Should -BeExactly 'Runtime.ps1'
      Test-Path -LiteralPath "$Stage/Plugins/$Id/$Id.psd1" -PathType Leaf | Should -BeTrue
    }
  }

  It 'ships only the expected licenses and notices with each opt-in parser, without a legacy worker' {
    foreach ($Id in 'Installer.AdvancedInstaller', 'Installer.NSIS') {
      (Get-FileHash -LiteralPath "$Stage/Plugins/$Id/LICENSE" -ErrorAction Stop).Hash |
        Should -BeExactly (Get-FileHash -LiteralPath "$Package/Plugins/$Id/LICENSE" -ErrorAction Stop).Hash
    }
    foreach ($Id in $OptionalIds) {
      $StagedModule = Join-Path $Stage "Plugins/$Id"
      $Owner = Join-Path $Package "Plugins/$Id"
      $Layout.Plugins[$Id].Requires | Should -Contain 'Installer.Toolkit'
      foreach ($Relative in 'LICENSE', 'NOTICE', 'Assets/THIRD-PARTY-NOTICES.md') {
        (Get-FileHash -LiteralPath "$StagedModule/$Relative" -ErrorAction Stop).Hash |
          Should -BeExactly (Get-FileHash -LiteralPath "$Owner/$Relative" -ErrorAction Stop).Hash -Because "$Id ships $Relative"
      }
      Get-Content -LiteralPath "$StagedModule/NOTICE" -Raw | Should -Match 'Assets/THIRD-PARTY-NOTICES\.md'
    }
    foreach ($Relative in 'Assets/Licenses/MIT.txt', 'THIRD-PARTY-NOTICES.md') {
      (Get-FileHash -LiteralPath "$Stage/Plugins/Installer.Toolkit/$Relative" -ErrorAction Stop).Hash |
        Should -BeExactly (Get-FileHash -LiteralPath "$Package/Plugins/Installer.Toolkit/$Relative" -ErrorAction Stop).Hash
    }
    Test-Path -LiteralPath "$Stage/Plugins/Installer.ParserWorker" | Should -BeFalse
    @(Get-ChildItem -LiteralPath $Stage -File -Recurse | Where-Object Name -In 'Cli.ps1', 'Invoke-Worker.ps1') |
      Should -HaveCount 0
  }

  It 'keeps optional parser modules unloaded by default and when disabled in a preset' {
    $Output = & $Pwsh -NoProfile -NonInteractive -WorkingDirectory $TestDrive -Command {
      param($Root, $PresetPath, $Optional)
      $ErrorActionPreference = 'Stop'
      $Ids = $Optional.Split(',')
      $Default = @(& "$Root/Import-Plugins.ps1" -Runtime)
      if ($Default.Count -or (Get-EnabledInstallerFamilyRegistry).Plugins.Count -or
        (Get-Module -All -Name $Ids)) {
        throw 'A parser loaded when only stage metadata and facades were present.'
      }
      foreach ($Command in 'Get-AdvancedInstallerInfo', 'Get-AdvancedInstallerMsiService', 'Get-InnoInfo', 'Get-InnoPascalScriptInfo',
        'Expand-InnoInstaller', 'Get-NSISInfo', 'Get-QtInstallerFrameworkInfo', 'Expand-QtInstallerFramework',
        'Get-SetupFactoryInfo', 'Expand-SetupFactoryInstaller') {
        if (!(Get-Command $Command -ErrorAction Ignore)) { throw "Missing facade command $Command." }
      }
      $Catalog = @(foreach ($Id in $Ids) { New-InstallerFamilyPluginDefinition -Path "$Root/Plugins/$Id/$Id.psd1" })
      Enable-InstallerParserPreset -Path $PresetPath -Catalog $Catalog
      $Registry = Get-EnabledInstallerFamilyRegistry
      if (@($Registry.Plugins.Id).Count -ne 1 -or $Registry.Plugins[0].Id -cne 'inno') {
        throw 'The preset did not select exactly Inno.'
      }
      if (Get-Module -All -Name ($Ids | Where-Object { $_ -cne 'Installer.Inno.InProcess' })) {
        throw 'An unselected parser loaded with the Inno preset.'
      }
      Disable-InstallerParserPreset
      if ((Get-EnabledInstallerFamilyRegistry).Plugins.Count) { throw 'The preset did not clear.' }
      'opt-in verified'
    } -args $Stage, $Preset, ($OptionalIds -join ',') 2>&1
    $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
    $Output | Should -Contain 'opt-in verified'
  }
}
