#Requires -Version 7.4

Describe 'Standalone WinGet installer analysis' -Skip:(-not $IsWindows) {
  BeforeAll {
    $Repo = (Get-Item "$PSScriptRoot/../..").FullName
    . "$Repo/Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1"
    $Stage = Join-Path $TestDrive 'analysis stage'
    $Build = "$Repo/Utilities/Testing/New-DumplingsPluginStage.ps1"
    $null = & $Build -Destination $Stage -Plugin WinGet.Analysis, Installer.AdvancedInstaller -IncludeCore
    $Optional = (& $Build -Destination "$TestDrive/optional parsers" -Plugin Installer.MSI.InProcess, Installer.AdvancedInstaller.InProcess,
      Installer.Inno.InProcess, Installer.NSIS.InProcess, Installer.QtInstallerFramework.InProcess, Installer.SetupFactory.InProcess).FullName
    $Preset = Join-Path $TestDrive 'installer-parsers.yaml'
    Set-Content -LiteralPath $Preset -Value @'
Version: 1
Instances:
  msi: { Plugin: msi, Config: { Reader: Native } }
  msi-service: { Plugin: Installer.AdvancedInstaller }
  advanced: { Plugin: advanced-installer, Bind: { advanced-installer-msi: msi-service } }
  inno: { Plugin: inno }
  nsis: { Plugin: nsis }
  qt: { Plugin: qt-installer-framework }
  setup: { Plugin: setup-factory }
'@
  }

  It 'projects genuine native and explicitly enabled installers without PackageModule or the legacy CLI' {
    $Fixtures = [ordered]@{
      'Installers/Burn/Python.Python.3.14/3.14.6/python-3.14.6-amd64.exe'                        = 'Burn'
      'Installers/SevenZipSfx/Mozilla.Firefox/128.0/Firefox Installer.exe'                       = '7z SFX'
      'Installers/WinRarSfx/Lakes.SCREENView/4.0.1/Lakes_SCREENView_4.0.1.exe'                   = 'WinRAR GUI SFX'
      'Installers/NSIS/ayangweb.BongoCat/1.1.0/BongoCat_1.1.0_x64-setup.exe'                     = 'NSIS/Nullsoft'
      'Installers/AdvancedInstaller/CodeSector.TeraCopy/3.9/teracopy3.9.exe'                     = 'Advanced Installer'
      'Installers/MSI/NickeManarin.ScreenToGif/2.43.2/ScreenToGif-2.43.2-x64.msi'                = 'MSI'
      'Installers/MSIX/Chill-Astro.LaminaCalculator/11.28000.16.0/Lamina_11.28000.16.0_x64.msix' = 'MSIX/AppX'
      'Installers/Inno/WinSCP.WinSCP/6.5.6/WinSCP-6.5.6-Setup.exe'                               = 'Inno Setup'
      'Installers/QtInstallerFramework/Qt.QtLinguist/5.12.2/qtlinguistinstaller-5.12.2.exe'      = 'Qt Installer Framework'
      'Installers/SetupFactory/Historical/7.0.1.0/ReNamer.exe'                                   = 'Setup Factory'
    }
    $Cases = @(foreach ($Fixture in $Fixtures.Keys) {
        $Path = Resolve-DumplingsTestFixturePath -RelativePath $Fixture
        if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "Offline fixture is missing: $Path" }
        @{ Path = $Path; Family = $Fixtures[$Fixture] }
      }) | ConvertTo-Json -Compress

    $Scratch = (New-Item -Path (Join-Path $TestDrive 'scratch') -ItemType Directory).FullName
    Push-Location $TestDrive
    try {
      $Output = & "$PSHOME/pwsh.exe" -NoProfile -NonInteractive -Command {
        param($Stage, $Cases, $Scratch, $Optional, $Preset)
        $ErrorActionPreference = 'Stop'
        $Global:DumplingsCache = $Scratch
        Import-Module "$Stage/PluginLayout.psm1"
        $Timings = [Collections.Generic.List[object]]::new()
        $null = & "$Stage/Import-Plugins.ps1" -ImportTiming $Timings -Runtime
        $Definition = New-DumplingsPluginServiceDefinition "$Stage" WinGet.Analysis
        if ($Definition.Provides[0] -cne 'WinGet.Analysis') { throw 'Incorrect analysis service binding.' }
        $Layout = Read-DumplingsPluginStore "$Stage"
        if ($Layout.Plugins.Contains('Installer.ParserWorker') -or (Get-EnabledInstallerFamilyRegistry).Plugins.Count -or
          (Get-ChildItem -LiteralPath "$Stage/Plugins" -Directory -Filter '*.InProcess')) {
          throw 'The analysis stage bundled or registered optional parsers by default.'
        }
        $Service = & "$Stage/Plugins/Installer.AdvancedInstaller/Runtime.ps1"
        $Service.Id = 'Installer.AdvancedInstaller'
        $Catalog = @($Service; foreach ($Manifest in Get-ChildItem "$Optional/Plugins/*/Installer.*.InProcess.psd1" -File) {
            New-InstallerFamilyPluginDefinition -Path $Manifest.FullName
          })
        Enable-InstallerParserPreset -Path $Preset -Catalog $Catalog
        if (($Timings.Plugin -join ',') -cne ($Layout.Order -join ',') -or $Timings.Where({ $_.Milliseconds -lt 0 }).Count) { throw 'Missing or out-of-order plugin timings.' }
        $CommandRuntime = Start-DumplingsPluginRuntime -Plugin $Definition
        try {
          $Bindings = $CommandRuntime.Registry.Resolve('WinGet.Analysis', 'WinGet.Analysis')
          if (($Bindings.Keys | Sort-Object) -join ',' -cne 'Get-InstallerAnalysis,Get-WinGetInstallerAnalysis') {
            throw 'Analysis declared a dependency command as one of its own exports.'
          }
        } finally { $CommandRuntime.Dispose() }
        foreach ($Id in 'Installer.Burn', 'Installer.SevenZipSfx', 'Installer.MSIX') {
          if (Get-Module -All -Name $Id) { throw "A standalone parser adapter loaded before first use: $Id." }
        }
        $ExpectedTypes = @{
          'Burn' = 'burn'; '7z SFX' = 'exe'; 'WinRAR GUI SFX' = 'exe'; 'NSIS/Nullsoft' = 'nullsoft'; 'Advanced Installer' = 'exe'
          'MSI' = 'wix'; 'MSIX/AppX' = 'msix'; 'Inno Setup' = 'inno'; 'Qt Installer Framework' = 'exe'; 'Setup Factory' = 'exe'
        }
        foreach ($Case in ($Cases | ConvertFrom-Json)) {
          $Result = Get-WinGetInstallerAnalysis -Path $Case.Path
          $Family = $Result.DetectedFamilies | Where-Object Family -CEQ $Case.Family
          if (!$Family -or $Family.ValidationStatus -ne 'ConfirmedParser' -or
            $Result.SuggestedManifestFields.InstallerType -notin $ExpectedTypes[$Case.Family]) {
            $Parsers = $Result.ParserResults | ConvertTo-Json -Depth 3 -Compress -WarningAction SilentlyContinue
            throw "Expected $($Case.Family) for $($Case.Path). Got type '$($Result.SuggestedManifestFields.InstallerType)': $Parsers"
          }
          "verified: $($Case.Family)"
        }
        $Unknown = Get-InstallerAnalysis -Path "$PSHOME/pwsh.exe"
        if ($Unknown.DetectedFamilies.Count -or @($Unknown.ParserResults | Where-Object Success).Count) {
          throw 'The stage made an unsupported classification for an unrelated executable.'
        }
        if (Get-Module PackageModule, InstallerParsers) { throw 'Unexpected legacy bootstrap in the analysis host.' }
        if (Get-ChildItem -LiteralPath $Scratch -Force) { throw 'Analysis left scratch files behind.' }
      } -args $Stage, $Cases, $Scratch, $Optional, $Preset 2>&1
      $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
      @($Output -like 'verified:*').Count | Should -Be $Fixtures.Count
    } finally {
      Pop-Location
    }
  }
}
