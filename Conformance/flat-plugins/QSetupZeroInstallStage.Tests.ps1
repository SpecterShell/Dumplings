#Requires -Version 7.4
# SPDX-License-Identifier: MIT

BeforeDiscovery {
  $script:qsetupZeroInstallCases = @(
    @{
      PluginId     = 'Installer.QSetup'
      FamilyId     = 'qsetup'
      FixturePath  = 'Installers/QSetup/Pantaray.QSetup/12.0.0.5/qstp.exe'
      NegativePath = 'Installers/ZeroInstall/DeepL.DeepL/Current/DeepLSetup.exe'
      Sha256       = 'E75A31A8E51757C9CA7C33EF836EAE8387139884F2C0B94A9BBD228EFA212ED7'
      Name         = 'QSetup Installation Suite'
      Code         = 'QSetup Installation Suite'
      Payload      = 'Composer.exe'
    }
    @{
      PluginId     = 'Installer.ZeroInstall'
      FamilyId     = 'zero-install'
      FixturePath  = 'Installers/ZeroInstall/DeepL.DeepL/Current/DeepLSetup.exe'
      NegativePath = 'Installers/QSetup/Pantaray.QSetup/12.0.0.5/qstp.exe'
      Sha256       = 'E46AA95BF47009CFEB86575ED8B86000E24BEF6F1A6093F5CB5519BC9E96F243'
      Name         = 'DeepL'
      Code         = 'https%3a##appdownload.deepl.com#windows#0install#deepl.xml'
      Payload      = 'BootstrapConfig.ini'
    }
  )
}

Describe '<PluginId> standalone native parser' -ForEach $script:qsetupZeroInstallCases -Skip:(-not $IsWindows) {
  It 'matches direct probing, aggregate inspection and extraction without a worker' {
    $repo = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '../..')).FullName
    . (Join-Path $repo 'Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1')
    $fixture = Resolve-DumplingsTestFixturePath $FixturePath
    $mismatch = Resolve-DumplingsTestFixturePath $NegativePath
    if (-not (Test-Path -LiteralPath $fixture -PathType Leaf) -or -not (Test-Path -LiteralPath $mismatch -PathType Leaf)) {
      Set-ItResult -Skipped -Because "Missing offline fixture: $fixture or $mismatch"
      return
    }
    (Get-DumplingsTestFixtureHash -Path $fixture) | Should -BeExactly $Sha256

    $export = Join-Path $repo 'Utilities/Testing/New-DumplingsPluginStage.ps1'
    $stage = & $export -Plugin $PluginId -Destination (Join-Path $TestDrive $PluginId)
    & "$PSScriptRoot/Support/Assert-StoreExport.ps1" -CheckoutStore "$repo/Modules/Dumplings.Plugins" -Stage $stage.FullName -Plugin $PluginId
    $manifest = Join-Path $stage.FullName "Plugins/$PluginId/$PluginId.psd1"
    $directManifest = Join-Path $repo "Modules/Dumplings.Plugins/Plugins/$PluginId/$PluginId.psd1"
    Test-Path -LiteralPath "$($stage.FullName)/Plugins/Installer.ParserBridge" | Should -BeFalse
    $registryModule = Join-Path $stage.FullName 'Plugins/Installer.Toolkit/Libraries/Infrastructure/InstallerFamilyRegistry.psm1'
    $proof = Join-Path $PSScriptRoot 'Support/Invoke-QSetupZeroInstallProof.ps1'
    $pwsh = Join-Path $PSHOME 'pwsh.exe'
    Push-Location -LiteralPath $TestDrive
    try {
      $direct = & $pwsh -NoProfile -NonInteractive -File $proof -Manifest $directManifest -Fixture $fixture -Mismatch $mismatch -Payload $Payload -Destination (Join-Path $TestDrive 'direct')
      $LASTEXITCODE | Should -Be 0
      $registered = & $pwsh -NoProfile -NonInteractive -File $proof -Manifest $manifest -Fixture $fixture -Mismatch $mismatch -Payload $Payload -Destination (Join-Path $TestDrive 'registered') -RegistryModule $registryModule
      $LASTEXITCODE | Should -Be 0
    } finally {
      Pop-Location
    }

    $expected = [Text.Json.Nodes.JsonNode]::Parse($direct)
    $actual = [Text.Json.Nodes.JsonNode]::Parse($registered)
    $control = $direct | ConvertFrom-Json
    $result = $registered | ConvertFrom-Json
    $control.Matches.Positive | Should -BeTrue
    $control.Matches.Negative | Should -BeFalse
    $result.Matches.Named | Should -BeExactly 'match'
    $result.Matches.Auto | Should -BeExactly $FamilyId
    $result.Matches.Candidates | Should -Be @($FamilyId)
    $result.Matches.Mismatch | Should -BeExactly 'mismatch'
    $result.Matches.MismatchResult | Should -BeNullOrEmpty
    [Text.Json.Nodes.JsonNode]::DeepEquals($actual['Info'], $expected['Info']) | Should -BeTrue
    $result.Info.DisplayName | Should -BeExactly $Name
    $result.Info.ProductCode | Should -BeExactly $Code
    [Text.Json.Nodes.JsonNode]::DeepEquals($actual['Files'], $expected['Files']) | Should -BeTrue
    $result.Files | Should -HaveCount 1
    (Split-Path -Leaf $result.Files[0].Name) | Should -BeExactly $Payload
    $result.Files[0].Length | Should -BeGreaterThan 0
  }
}
