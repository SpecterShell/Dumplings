#Requires -Version 7.4
# SPDX-License-Identifier: MIT

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares BeforeAll variables with It blocks at runtime.')]
param()

Describe 'Standalone TigerSetup and Astrum installer plugins' -Skip:(-not $IsWindows) {
  BeforeAll {
    $repo = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '../..')).FullName
    $packageRoot = Join-Path $repo 'Modules/Dumplings.Plugins'
    . (Join-Path $packageRoot 'Tests/Support/TestFixture.ps1')
    $build = Join-Path $repo 'Utilities/Testing/New-DumplingsPluginStage.ps1'
    $toolkit = & $build -Destination (Join-Path $TestDrive 'toolkit') -Plugin Installer.Toolkit
    $hostRoot = Join-Path $toolkit.FullName 'Plugins/Installer.Toolkit'
    $stages = @{}
    foreach ($family in 'TigerSetup', 'AstrumInstallWizard') {
      $assembled = & $build -Destination (Join-Path $TestDrive "$family assembled") -Plugin "Installer.$family"
      $relocated = Join-Path $TestDrive "$family relocated"
      Move-Item -LiteralPath $assembled.FullName -Destination $relocated
      $stages[$family] = $relocated
    }
    $proof = Join-Path $TestDrive 'Invoke-TigerSetupAstrumProof.ps1'
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Support/Invoke-TigerSetupAstrumProof.ps1') -Destination $proof
    $plain = Join-Path $TestDrive 'plain file.exe'
    [IO.File]::WriteAllText($plain, 'not an installer')

    function Invoke-NativeFamilyProof ($Parameters) {
      $output = & (Join-Path $PSHOME 'pwsh.exe') -NoProfile -NonInteractive -File $proof @Parameters 2>&1
      $LASTEXITCODE | Should -Be 0 -Because ($output -join [Environment]::NewLine)
      $output | ConvertFrom-Json -AsHashtable
    }
  }

  It '<Family> stages alone with no automatic registration, worker, or unrelated installer library' -ForEach @(
    @{ Family = 'TigerSetup' }, @{ Family = 'AstrumInstallWizard' }
  ) {
    $id = "Installer.$Family"
    $stage = $stages[$Family]
    & "$PSScriptRoot/Support/Assert-StoreExport.ps1" -CheckoutStore $packageRoot -Stage $stage -Plugin $id
    (Import-PowerShellDataFile -LiteralPath "$stage/Plugins/$id/Plugin.psd1").Runtime | Should -BeExactly 'Runtime.ps1'
    $pluginRoot = Join-Path $stage "Plugins/$id"
    (Get-ChildItem -LiteralPath (Join-Path $pluginRoot 'Libraries/Installers') -File -Filter '*.psm1').Name | Should -BeExactly "$Family.psm1"
    @(Get-ChildItem -LiteralPath $stage -Recurse -File -Include Cli.ps1, Invoke-Worker.ps1, InstallerBridge.psm1) | Should -HaveCount 0
    foreach ($file in 'LICENSE', 'NOTICE', "Libraries/Installers/${Family}FormatCatalog.psd1") {
      Test-Path -LiteralPath (Join-Path $pluginRoot $file) -PathType Leaf | Should -BeTrue -Because $file
    }
  }

  It '<Family> <Version> matches direct native metadata and validates its catalog and extraction contract' -ForEach @(
    @{
      Family = 'TigerSetup'; Version = '0.14.0'; Hash = '9D6E322A8EA3205F8E32EEDABD4230A9BE90157334359682D18DF7A4F9322C20'
      Expected = @{ DisplayName = 'TigerSetup'; ProductCode = 'ItTiger.TigerSetup'; FormatVersion = '3.0'; FormatProfile = 'CompressedMetadata3'; MetadataSchema = 2; Role = 'Installer' }
      Name = 'tiger-setup.exe'; PayloadName = 'tiger-setup.exe'; PayloadSize = 3052544; PayloadHash = '59E537139F0DE6C3D295FE57CBA3269AF21786537933A61DDE139C6A3CEAB5F1'
    }
    @{
      Family = 'AstrumInstallWizard'; Version = '1.80'; Hash = '71D6C6361D2B069E7B28AC9B460FD47A4AF71C07A5A82D2B0349623D9F0636A0'
      Expected = @{ DisplayName = 'Astrum InstallWizard'; FormatCatalogId = 'astrum-1'; ConfigurationProfile = 'Legacy1'; ContainerRoute = 'Astrum1/LegacySingleFile'; CatalogVersion = 1; PayloadCount = 148 }
    }
    @{
      Family = 'AstrumInstallWizard'; Version = '2.01.50'; Hash = 'DA0D51CE828C3AC56248725E4130D641F306921AF850E8522340928A4B1F3EB6'
      Expected = @{ DisplayName = 'Astrum InstallWizard 2'; FormatCatalogId = 'astrum-2'; ConfigurationProfile = 'Early2'; ContainerRoute = 'Astrum2/SingleFile'; CatalogVersion = 1; PayloadCount = 157 }
    }
    @{
      Family = 'AstrumInstallWizard'; Version = '2.29.50'; Hash = '657A8F9CC933A5E11378F65378FE55347A45781948D300A12FE0FD41256C2F8A'
      Expected = @{ DisplayName = 'Astrum InstallWizard 2'; FormatCatalogId = 'astrum-2'; ConfigurationProfile = 'Modern2'; ContainerRoute = 'Astrum2/SingleFile'; CatalogVersion = 1; PayloadCount = 124 }
      Name = '*converter.exe'; PayloadName = 'converter.exe'; PayloadSize = 131072
    }
  ) {
    $asset = if ($Family -eq 'TigerSetup') { "IT-Tiger.TigerSetup/$Version/TigerSetup-$Version-Setup.exe" } else { "Thraex.AstrumInstallWizard/$Version/setup.exe" }
    $fixture = Resolve-DumplingsTestFixturePath "Installers/$Family/$asset"
    if (-not (Test-Path -LiteralPath $fixture -PathType Leaf)) {
      Set-ItResult -Skipped -Because "Missing offline fixture: $fixture"
      return
    }
    (Get-DumplingsTestFixtureHash -Path $fixture) | Should -BeExactly $Hash
    $id = "Installer.$Family"
    $params = @{ Fixture = $fixture; Plain = $plain }
    if ($Name) { $params.PayloadPattern = $Name }
    $direct = Invoke-NativeFamilyProof ($params + @{
        Manifest   = Join-Path $packageRoot "Plugins/$id/$id.psd1"
        DirectRoot = $packageRoot
        Work       = Join-Path $TestDrive "$Family $Version direct"
      })
    $staged = Invoke-NativeFamilyProof ($params + @{
        Manifest = Join-Path $stages[$Family] "Plugins/$id/$id.psd1"
        HostRoot = $hostRoot
        Work     = Join-Path $TestDrive "$Family $Version staged"
      })
    (ConvertTo-Json -InputObject $staged.Info -Compress) | Should -BeExactly (ConvertTo-Json -InputObject $direct.Info -Compress)
    $staged.Info.DisplayVersion | Should -BeExactly $Version
    foreach ($key in $Expected.Keys) { $staged.Info[$key] | Should -BeExactly $Expected[$key] -Because $key }
    if ($Name) {
      (ConvertTo-Json -InputObject $staged.Payload -Compress) | Should -BeExactly (ConvertTo-Json -InputObject $direct.Payload -Compress)
      $staged.Payload | Should -HaveCount 1
      $staged.Payload[0].Name | Should -BeExactly $PayloadName
      $staged.Payload[0].Length | Should -Be $PayloadSize
      if ($PayloadHash) { $staged.Payload[0].Sha256 | Should -BeExactly $PayloadHash }
    }
  }
}
