#Requires -Version 7.4
# SPDX-License-Identifier: MIT

Describe 'Staged installer parser boundaries' -Skip:(-not $IsWindows) {
  BeforeAll {
    $repo = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '../..')).FullName
    $build = Join-Path $repo 'Utilities/Testing/New-DumplingsPluginStage.ps1'
    $hostStage = (& $build -Destination (Join-Path $TestDrive 'host only') -Plugin Installer.NSIS, Installer.AdvancedInstaller).FullName
    $pwsh = Join-Path $PSHOME 'pwsh.exe'
  }

  It 'stages the facade and MSI service without registering GPL families or installing the CLI' {
    $output = & $pwsh -NoProfile -NonInteractive -Command {
      param($Stage)
      $ErrorActionPreference = 'Stop'
      $families = @(& (Join-Path $Stage 'Import-Plugins.ps1'))
      Import-Module (Join-Path $Stage 'PluginLayout.psm1')
      $layout = Read-DumplingsPluginStore -Path $Stage
      @{
        Families    = @($families.Id | Sort-Object)
        Plugins     = @($layout.Order)
        Commands    = @(Get-Command Enable-InstallerParserPreset, Get-NSISInfo, Get-AdvancedInstallerMsiService | ForEach-Object Name)
        ServicePath = (Get-Command Get-AdvancedInstallerMsiService).Module.Path
        Core        = Test-Path -LiteralPath (Join-Path $Stage 'Core')
        Worker      = Test-Path -LiteralPath (Join-Path $Stage 'Plugins/Installer.ParserWorker')
      } | ConvertTo-Json -Compress
    } -args $hostStage 2>&1
    $LASTEXITCODE | Should -Be 0 -Because ($output -join "`n")
    $result = $output | ConvertFrom-Json
    $result.Families | Should -BeNullOrEmpty
    $result.Core | Should -BeFalse
    $result.Commands | Should -Be @('Enable-InstallerParserPreset', 'Get-NSISInfo', 'Get-AdvancedInstallerMsiService')
    $result.ServicePath | Should -BeExactly (Join-Path $hostStage 'Plugins/Installer.AdvancedInstaller/Installer.AdvancedInstaller.MsiService.psm1')
    $result.Plugins | Should -Not -Contain 'Installer.NSIS.InProcess'
    $result.Plugins | Should -Not -Contain 'Installer.ParserWorker'
    $result.Worker | Should -BeFalse
  }

  It 'keeps the host filesystem module and the narrow family helper separate' {
    $familyStage = (& $build -Destination (Join-Path $TestDrive 'direct family') -Plugin Installer.NSIS.InProcess).FullName
    $plugins = Join-Path $repo 'Modules/Dumplings.Plugins/Plugins'
    (Get-FileHash -LiteralPath "$familyStage/Plugins/Installer.Toolkit/Libraries/ParserSupport/FileSystem.psm1").Hash |
      Should -BeExactly (Get-FileHash -LiteralPath "$plugins/Installer.Toolkit/Libraries/ParserSupport/FileSystem.psm1").Hash
    (Get-FileHash -LiteralPath "$hostStage/Plugins/Installer.Toolkit/Libraries/Infrastructure/FileSystem.psm1").Hash |
      Should -BeExactly (Get-FileHash -LiteralPath "$plugins/Installer.Toolkit/Libraries/Infrastructure/FileSystem.psm1").Hash
  }

  It 'cannot stage the retired parser worker' {
    $Destination = Join-Path $TestDrive 'retired CLI'
    { & $build -Destination $Destination -Plugin Installer.ParserWorker } | Should -Throw '*Unknown plugin*'
    Test-Path -LiteralPath $Destination | Should -BeFalse
  }
}
