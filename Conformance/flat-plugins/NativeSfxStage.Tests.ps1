#Requires -Version 7.4

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares BeforeAll variables with It blocks at runtime.')]
param()

Describe 'Standalone native SFX families' -Skip:(-not $IsWindows) {
  BeforeAll {
    $Root = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '../..')).FullName
    $Source = Join-Path $Root 'Modules/Dumplings.Plugins'
    . (Join-Path $Source 'Tests/Support/TestFixture.ps1')
    $Build = Join-Path $Root 'Utilities/Testing/New-DumplingsPluginStage.ps1'
    $HostStage = (& $Build -Destination (Join-Path $TestDrive 'toolkit') -Plugin Installer.Toolkit).FullName
    $Pwsh = Join-Path $PSHOME 'pwsh.exe'
    $Proof = Join-Path $PSScriptRoot 'Support/Invoke-NativeSfxProof.ps1'
    $Stages = @{}
    foreach ($Module in 'SevenZipSfx', 'WinRarSfx') {
      $Id = "Installer.$Module"
      $Built = & $Build -Destination (Join-Path $TestDrive "build $Module") -Plugin $Id
      $Stage = Join-Path $TestDrive "relocated $Module"
      Move-Item -LiteralPath $Built.FullName -Destination $Stage
      $Stages[$Module] = $Stage
    }
  }

  It 'stages only the declared <Module> files and dependency preloads' -ForEach @(
    @{ Module = 'SevenZipSfx' }
    @{ Module = 'WinRarSfx' }
  ) {
    $Id = "Installer.$Module"
    $Stage = $Stages[$Module]
    $Plugin = Join-Path $Stage "Plugins/$Id"
    & "$PSScriptRoot/Support/Assert-StoreExport.ps1" -CheckoutStore $Source -Stage $Stage -Plugin $Id
    $Owner = Import-PowerShellDataFile -LiteralPath "$Plugin/Plugin.psd1"
    $Owner.Dependencies | Should -Be @('Content.Text', 'Installer.Toolkit')
    $Owner.Runtime | Should -BeExactly 'Runtime.ps1'
    $Manifest = Import-PowerShellDataFile -LiteralPath (Join-Path $Plugin "$Id.psd1")
    $Manifest.PrivateData.NativeParser.Module | Should -BeExactly $Module
    $Manifest.PrivateData.DumplingsInstallerPlugin.ContractVersion | Should -Be 1
    $Manifest.FunctionsToExport | Should -BeExactly 'New-NativeInstallerFamilyPlugin'
    foreach ($Preload in $Manifest.PrivateData.NativeParser.Imports) {
      Test-Path -LiteralPath (Join-Path $Plugin $Preload) -PathType Leaf | Should -BeTrue
    }
    $Files = @(Get-ChildItem -LiteralPath $Plugin -File -Recurse | ForEach-Object { [IO.Path]::GetRelativePath($Plugin, $_.FullName).Replace('\', '/') })
    $Files | Should -Contain 'LICENSE'
    $Files | Should -Contain 'NOTICE'
    (Get-Content -LiteralPath "$Stage/Plugins/Installer.Toolkit/THIRD-PARTY-NOTICES.md" -Raw) | Should -Match 'SharpCompress'
    $Files | Should -Not -Contain 'Libraries/Infrastructure/InstallerBridge.psm1'
    $Files | Should -Not -Contain 'Cli.ps1'
  }

  It 'matches direct inspection and extraction for <FixtureName> and rejects unrelated input' -ForEach @(
    @{
      Module = 'SevenZipSfx'; Family = 'seven-zip-sfx'; Alias = '7-Zip SFX'
      FixtureName         = 'Firefox Installer.exe'
      FixtureRelativePath = 'Installers/SevenZipSfx/Mozilla.Firefox/128.0/Firefox Installer.exe'
      Sha256              = '1A78638132B94D3E4F9CF7EE5AF56D367AFD7F4CC6B76F287F32DFF2DA68071F'
      Format = '7z SFX'; Selector = 'setup-stub.exe'; CommandLine = 'setup-stub.exe'
    }
    @{
      Module = 'WinRarSfx'; Family = 'winrar-sfx'; Alias = 'WinRAR GUI SFX'
      FixtureName = 'Lakes_SCREENView_4.0.1.exe'
      Sha256      = 'D750B1A8DF45E61CBDAD96A6B346781C90DC3DBAA24EC2DF521F66648CED5E91'
      Format = 'WinRAR GUI SFX (RAR4)'; Selector = 'setup.exe'; CommandLine = 'setup.exe /w'
    }
    @{
      Module = 'WinRarSfx'; Family = 'winrar-sfx'; Alias = 'WinRAR SFX'
      FixtureName = 'RARLab_WinRAR_7.23.0_x64.exe'
      Sha256      = '8FF0DAF3ED564CC743C0E23FF2E253997FFC74460F9673F0B6DD037B2DB4CE7B'
      Format = 'WinRAR GUI SFX (RAR5)'; Selector = 'Uninstall.exe'; CommandLine = 'uninstall.exe /setup'
    }
  ) {
    $RelativePath = if ($FixtureRelativePath) { $FixtureRelativePath } else { Resolve-DumplingsTestFixtureCatalogPath $FixtureName }
    $Fixture = Resolve-DumplingsTestFixturePath $RelativePath
    if (-not (Test-Path -LiteralPath $Fixture -PathType Leaf)) {
      Set-ItResult -Skipped -Because "Missing offline fixture: $Fixture"
      return
    }
    (Get-DumplingsTestFixtureHash -Path $Fixture) | Should -BeExactly $Sha256
    $Id = "Installer.$Module"
    $Case = (New-Item -Path (Join-Path $TestDrive $FixtureName) -ItemType Directory).FullName
    $Direct = (New-Item -Path (Join-Path $Case 'direct caller') -ItemType Directory).FullName
    $Registry = (New-Item -Path (Join-Path $Case 'external caller') -ItemType Directory).FullName
    $BareArchive = Join-Path $Case 'bare archive.bin'
    $Decoy = Join-Path $Case 'marker only.exe'
    Copy-Item -LiteralPath $Pwsh -Destination $Decoy
    $Marker = if ($Module -eq 'SevenZipSfx') {
      [Text.Encoding]::ASCII.GetBytes(";!@Install@!UTF-8!`nRunProgram=`"setup.exe`"`n;!@InstallEnd@!") + [Convert]::FromHexString('377ABCAF271C')
    } else { [Convert]::FromHexString('526172211A070100') }
    $Stream = [IO.File]::Open($Decoy, [IO.FileMode]::Append)
    try { $Stream.Write([byte[]]$Marker) } finally { $Stream.Dispose() }

    $Common = @{
      Fixture = $Fixture; Selector = $Selector; FamilyAlias = $Alias; Unrelated = $Pwsh; BareArchive = $BareArchive; Decoy = $Decoy
    }
    Push-Location -LiteralPath $Case
    try {
      $DirectJson = & $Pwsh -NoProfile -NonInteractive -File $Proof @Common -WorkDirectory $Direct -SourceRoot $Source `
        -Manifest (Join-Path $Source "Plugins/$Id/$Id.psd1")
      if ($LASTEXITCODE) { throw "Direct parser process failed ($LASTEXITCODE) for $FixtureName." }
      $RegistryJson = & $Pwsh -NoProfile -NonInteractive -File $Proof @Common -WorkDirectory $Registry -HostStage $HostStage `
        -Manifest (Join-Path $Stages[$Module] "Plugins/$Id/$Id.psd1")
      if ($LASTEXITCODE) { throw "Registry process failed ($LASTEXITCODE) for $FixtureName." }
    } finally {
      Pop-Location
    }

    $Expected = [Text.Json.Nodes.JsonNode]::Parse($DirectJson)
    $Actual = [Text.Json.Nodes.JsonNode]::Parse($RegistryJson)
    foreach ($Property in 'Detection', 'Mismatches', 'Inspection', 'Payloads') {
      [Text.Json.Nodes.JsonNode]::DeepEquals($Actual[$Property], $Expected[$Property]) | Should -BeTrue -Because "$Property must match the direct parser"
    }
    $Result = ConvertFrom-Json -InputObject $RegistryJson -AsHashtable -Depth 100
    $Result.Family | Should -BeExactly $Family
    $Result.Detection | Should -BeExactly 'match'
    $Result.Mismatches | Should -Be @('mismatch', 'mismatch', 'mismatch')
    $Result.Inspection.Format | Should -BeExactly $Format
    $Result.Inspection.NestedFiles | Should -Contain $Selector
    $Result.Inspection.WritesAppsAndFeaturesEntry | Should -BeFalse
    $Result.Inspection.DisplayName | Should -BeNullOrEmpty
    if ($Module -eq 'SevenZipSfx') {
      $Result.Inspection.CommandSource | Should -BeExactly 'RunProgram'
      $Result.Inspection.CommandLine | Should -BeExactly $CommandLine
    } else {
      $Result.Inspection.Commands[0].Stage | Should -BeExactly 'Setup'
      $Result.Inspection.Commands[0].Command.CommandLine | Should -BeExactly $CommandLine
      $Result.Inspection.Comment | Should -Not -BeNullOrEmpty
    }
    $Result.Payloads | Should -HaveCount 2
    $Result.Payloads.Path | Should -Contain $Selector
    $Result.Payloads[0].Sha256 | Should -BeExactly $Result.Payloads[1].Sha256
  }
}
