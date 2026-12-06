#Requires -Version 7.4

Describe 'Preset-gated staged installer facades' -Skip:(-not $IsWindows) {
  BeforeAll {
    $root = (Get-Item (Join-Path $PSScriptRoot '../..')).FullName
    . "$root/Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1"
    $facades = 'Installer.Inno', 'Installer.QtInstallerFramework', 'Installer.SetupFactory'
    $stage = (& "$root/Utilities/Testing/New-DumplingsPluginStage.ps1" -Destination "$TestDrive/host" -Plugin ($facades + $facades.ForEach({ "$_.InProcess" })) -IncludeCore).FullName
    $processLimit = Join-Path $PSScriptRoot 'Support/ChildProcessLimit.cs'
  }

  It 'inspects a real <Family> installer only while its preset is active' -Tag RealFixture -ForEach @(
    @{ Family = 'Inno'; Id = 'inno'; Asset = 'winscp-6.5.6-setup.exe'; Command = 'Get-InnoFormatInfo' }
    @{ Family = 'QtInstallerFramework'; Id = 'qt-installer-framework'; Asset = 'qt-ifw-1.5.0.exe'; Command = 'Get-QtInstallerFrameworkFormatInfo' }
    @{ Family = 'SetupFactory'; Id = 'setup-factory'; Asset = 'OutCALL-2.0.exe'; Command = 'Get-SetupFactoryInfo' }
  ) {
    $path = Resolve-DumplingsTestFixturePath (Resolve-DumplingsTestFixtureCatalogPath $Asset)
    if (!(Test-Path -LiteralPath $path -PathType Leaf)) { Set-ItResult -Skipped -Because "Missing offline fixture: $path"; return }
    $preset = Join-Path $TestDrive "$Id.yaml"
    Set-Content -LiteralPath $preset -Value "Version: 1`nInstances:`n  selected: { Plugin: $Id }"
    $text = & "$PSHOME/pwsh.exe" -NoProfile -NonInteractive -Command {
      param($stage, $family, $id, $command, $path, $preset, $processLimit)
      $ErrorActionPreference = 'Stop'
      Add-Type -Path $processLimit
      [Dumplings.Conformance.ChildProcessLimit]::BlockInCurrentProcess()
      $families = @(& "$stage/Import-Plugins.ps1" -Plugin "Installer.$family" -Runtime)
      if ($families.Count -or (Get-EnabledInstallerFamilyRegistry).Plugins.Count) { throw 'The staged facade registered a parser without a preset.' }
      function Assert-ParserDisabled {
        try { $null = & $command -Path $path; throw 'A disabled parser returned evidence.' }
        catch { if ($_.Exception.Message -notmatch 'preset') { throw } }
      }
      Assert-ParserDisabled
      $Catalog = New-InstallerFamilyPluginDefinition -Path "$stage/Plugins/Installer.$family.InProcess/Installer.$family.InProcess.psd1"
      Enable-InstallerParserPreset -Path $preset -Catalog @($Catalog)
      if ((Get-EnabledInstallerFamilyRegistry).Plugins.Id -cne $id) { throw 'The preset activated the wrong family.' }
      $result = & $command -Path $path
      if (!$result -or (Test-Path -LiteralPath "$stage/Plugins/Installer.ParserWorker")) { throw 'Expected detached evidence without an installed worker.' }
      Disable-InstallerParserPreset
      Assert-ParserDisabled
      'inspected'
    } -args $stage, $Family, $Id, $Command, $path, $preset, $processLimit 2>&1
    $LASTEXITCODE | Should -Be 0 -Because ($text -join "`n")
    $text | Should -Contain 'inspected'
  }
}
