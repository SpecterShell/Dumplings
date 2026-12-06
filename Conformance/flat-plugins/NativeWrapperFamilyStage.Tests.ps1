#Requires -Version 7.4
# SPDX-License-Identifier: MIT

BeforeDiscovery {
  $script:nativeWrapperCases = @(
    @{
      Label       = 'Chromium mini-installer'
      Plugin = 'Installer.ChromiumSetup'; FamilyId = 'chromium-setup'
      FixturePath = 'Installers/ChromiumSetup/360.360Ent/13.3.4100.143/360.360Ent-13.3.4100.143-x86.exe'
      Sha256      = '9EDBE13CBEC068F5E0B7AF478E1C6654C303282EF501E41CFA1D652AA86222D0'
      Payload     = 'setup.exe'
      Evidence    = @{ Variant = 'ChromiumMiniInstaller'; ProductCode = $null }
    }
    @{
      Label       = 'Chromium Updater'
      Plugin = 'Installer.ChromiumSetup'; FamilyId = 'chromium-setup'
      FixturePath = 'Installers/ChromiumSetup/Google.GoogleUpdater/151.0.7910.0/GoogleUpdaterSetup-151.0.7910.0.exe'
      Sha256      = '1C96CF55267560679C47EE05D4908A11A8A476392F42BC37FAF9D9C38221EAD7'
      Payload     = 'bin\updater.exe'
      Evidence    = @{ Variant = 'ChromiumUpdater'; IsOnlineBootstrapper = $false }
    }
    @{
      Label       = 'Omaha'
      Plugin = 'Installer.ChromiumSetup'; FamilyId = 'chromium-setup'
      FixturePath = 'Installers/ChromiumSetup/Google.GoogleUpdater/1.3.35.452/GoogleUpdateSetup-1.3.35.452.exe'
      Sha256      = 'BD033C07759ED01D78C7D7E5A1B405654046F47793EB422B3BC37634E3ADE991'
      Payload     = 'GoogleUpdate.exe'
      Evidence    = @{ Variant = 'Omaha'; OuterProductVersion = '1.3.35.452' }
    }
    @{
      Label       = 'dotNetInstaller configured MSI'
      Plugin = 'Installer.DotNetInstaller'; FamilyId = 'dotnet-installer'
      FixturePath = 'Installers/dotNetInstaller/OfficialSamples/2.3/Samples_PackagedSetup_Package_Setup.exe'
      Sha256      = '0EFAB431EBD321002C333F9AD320CA7AE79C2032594A1106A4633BD8BB38ADA1'
      Payload     = 'Simple\Simple.msi'
      Evidence    = @{ SchemaVersion = '2.3.16.0'; ProductCode = '{89DD6045-A45B-4ED4-9C06-E93316D52A1D}' }
    }
    @{
      Label       = 'IExpress'
      Plugin = 'Installer.IExpress'; FamilyId = 'iexpress'
      FixturePath = 'Installers/IExpress/Microsoft.NetMon/3.4/NM34_x64.exe'
      Sha256      = '3A443055A478384DDD184C39A7B1ACEA9F213719D26E93204F782CB14DFB562A'
      Payload     = 'nmsetup.vbs'
      Evidence    = @{ Format = 'IExpress'; ExecutedPayloads = @('nmsetup.vbs') }
    }
    @{
      Label       = 'Dell historical ZIP with directly selected MSI'
      Plugin = 'Installer.DellUpdatePackage'; FamilyId = 'dell-update-package'
      FixturePath = 'Installers/DellUpdatePackage/Catalog.NN71R/8.1.0/setup.exe'
      Sha256      = 'E7E0150ECF4114F13F21E3E45DCA2E77889D348F5086567FEA64E0BB0C57119D'
      Payload     = 'omcix64.msi'
      Evidence    = @{ ContainerRoute = 'Zip'; NestedFamily = 'MSI'; ProductCode = '{D390C5DD-9312-4F70-B3B1-4EAE635CDA17}' }
    }
    @{
      Label       = 'Dell 7z wrapper with selected EXE'
      Plugin = 'Installer.DellUpdatePackage'; FamilyId = 'dell-update-package'
      FixturePath = 'Installers/DellUpdatePackage/Dell.CommandUpdate/5.7.2/setup.exe'
      Sha256      = '5C20E1A352FDBC0A9759504DB37C7B8C694F4024F5F5313C5130C0959BE8D484'
      Payload = 'Mup.xml'; OuterOnly = $true
      Evidence    = @{ ContainerRoute = 'SevenZip'; ProductVersion = '5.7.2'; ProductCode = $null }
    }
  )
}

Describe '<Label> standalone parity' -ForEach $script:nativeWrapperCases -Skip:(-not $IsWindows) {
  It 'matches direct structural detection, aggregate evidence, and extraction' {
    $repo = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '../..')).FullName
    . (Join-Path $repo 'Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1')
    $fixture = Resolve-DumplingsTestFixturePath $FixturePath
    $negativePath = $FamilyId -eq 'iexpress' ? 'Installers/dotNetInstaller/OfficialSamples/2.3/Samples_PackagedSetup_Package_Setup.exe' : 'Installers/IExpress/Microsoft.NetMon/3.4/NM34_x64.exe'
    $negative = Resolve-DumplingsTestFixturePath $negativePath
    if (-not (Test-Path -LiteralPath $fixture -PathType Leaf) -or -not (Test-Path -LiteralPath $negative -PathType Leaf)) {
      Set-ItResult -Skipped -Because "Missing offline fixture: $fixture or $negative"
      return
    }
    (Get-DumplingsTestFixtureHash -Path $fixture) | Should -BeExactly $Sha256

    $export = Join-Path $repo 'Utilities/Testing/New-DumplingsPluginStage.ps1'
    $exported = & $export -Plugin $Plugin -Destination (Join-Path $TestDrive $Plugin)
    $relocated = Join-Path $TestDrive "relocated $Plugin"
    [IO.Directory]::Move($exported.FullName, $relocated)
    & "$PSScriptRoot/Support/Assert-StoreExport.ps1" -CheckoutStore "$repo/Modules/Dumplings.Plugins" -Stage $relocated -Plugin $Plugin
    $manifest = Join-Path $relocated "Plugins/$Plugin/$Plugin.psd1"
    $directManifest = Join-Path $repo "Modules/Dumplings.Plugins/Plugins/$Plugin/$Plugin.psd1"
    Test-Path -LiteralPath "$relocated/Plugins/Installer.ParserBridge" | Should -BeFalse
    $registry = Join-Path $relocated 'Plugins/Installer.Toolkit/Libraries/Infrastructure/InstallerFamilyRegistry.psm1'
    $proof = Join-Path $PSScriptRoot 'Support/Invoke-NativeWrapperFamilyProof.ps1'
    $pwsh = Join-Path $PSHOME 'pwsh.exe'
    $directOptions = @(if ($OuterOnly) { '-OuterOnly' })
    Push-Location -LiteralPath $TestDrive
    try {
      $direct = & $pwsh -NoProfile -NonInteractive -File $proof -Manifest $directManifest -Fixture $fixture -Mismatch $negative -Payload $Payload -Destination (Join-Path $TestDrive 'direct') @directOptions
      $LASTEXITCODE | Should -Be 0
      $registered = & $pwsh -NoProfile -NonInteractive -File $proof -Manifest $manifest -Fixture $fixture -Mismatch $negative -Payload $Payload -Destination (Join-Path $TestDrive 'registry') -RegistryModule $registry
      $LASTEXITCODE | Should -Be 0
    } finally {
      Pop-Location
    }

    $reference = $direct | ConvertFrom-Json
    $result = $registered | ConvertFrom-Json
    $reference.Probes.Positive | Should -BeTrue
    $reference.Probes.Negative | Should -BeFalse
    $result.Probes.Match | Should -BeExactly 'match'
    $result.Probes.Mismatch | Should -BeExactly 'mismatch'
    $result.Probes.Family | Should -BeExactly $FamilyId
    $result.Probes.NegativeInfo | Should -BeNullOrEmpty
    foreach ($field in $Evidence.GetEnumerator()) {
      $result.Info.PSObject.Properties.Name | Should -Contain $field.Key
      (ConvertTo-Json -InputObject $result.Info.($field.Key) -Compress) | Should -BeExactly (ConvertTo-Json -InputObject $field.Value -Compress) -Because $field.Key
    }
    $expected = [Text.Json.Nodes.JsonNode]::Parse($direct)
    $actual = [Text.Json.Nodes.JsonNode]::Parse($registered)
    [Text.Json.Nodes.JsonNode]::DeepEquals($actual['Info'], $expected['Info']) | Should -BeTrue
    [Text.Json.Nodes.JsonNode]::DeepEquals($actual['Files'], $expected['Files']) | Should -BeTrue
    $result.Files | Should -HaveCount 1
    (Split-Path -Leaf $result.Files[0].Name) | Should -Be (Split-Path -Leaf $Payload)
    $result.Files[0].Length | Should -BeGreaterThan 0
  }
}
