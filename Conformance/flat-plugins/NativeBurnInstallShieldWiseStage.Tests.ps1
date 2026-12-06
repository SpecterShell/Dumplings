#Requires -Version 7.4
# SPDX-License-Identifier: MIT

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', 'PluginStage', Justification = 'Pester shares BeforeAll setup with It blocks.')]
param()

Describe 'Standalone Burn, InstallShield, and Wise' -Skip:(-not $IsWindows) {
  BeforeAll {
    $Root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
    . (Join-Path $Root 'Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1')
    $Build = Join-Path $Root 'Utilities/Testing/New-DumplingsPluginStage.ps1'
    $HostStage = (& $Build -Destination (Join-Path $TestDrive 'host') -Plugin Installer.MSI).FullName
    $PluginStage = Join-Path $TestDrive 'relocated native parsers'
    $Built = & $Build -Destination (Join-Path $TestDrive 'assembled') -Plugin Installer.Burn, Installer.InstallShield, Installer.Wise
    Move-Item -LiteralPath $Built.FullName -Destination $PluginStage
    $Proof = Join-Path $PSScriptRoot 'Support/Invoke-NativeBurnInstallShieldWiseProof.ps1'

    function Invoke-NativeProof ([string]$Path, [string]$Family, [string]$Detail, [switch]$Standalone) {
      $Scratch = Join-Path $TestDrive ([guid]::NewGuid().ToString())
      $null = New-Item -ItemType Directory -Path $Scratch
      Push-Location -LiteralPath $Scratch
      try {
        $Arguments = @(
          '-Root', $Root, '-HostStage', $HostStage, '-PluginStage', $PluginStage,
          '-Fixture', $Path, '-Scratch', $Scratch, '-Family', $Family, '-Detail', $Detail
        )
        if ($Standalone) { $Arguments += '-Standalone' }
        $Output = & (Join-Path $PSHOME 'pwsh.exe') -NoProfile -NonInteractive -File $Proof @Arguments 2>&1
        $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
        $Output -join "`n"
      } finally { Pop-Location }
    }
  }

  It 'stages the three installer owners and their dependencies and rejects misleading markers' {
    & "$PSScriptRoot/Support/Assert-StoreExport.ps1" -CheckoutStore "$Root/Modules/Dumplings.Plugins" -Stage $PluginStage -Plugin Installer.Burn, Installer.InstallShield, Installer.Wise
    @(Get-ChildItem -LiteralPath $PluginStage -File -Recurse | Where-Object Name -In 'Cli.ps1', 'Invoke-Worker.ps1', 'InstallerBridge.psm1', 'PackageModule.psd1') |
      Should -HaveCount 0
    (Get-ChildItem -LiteralPath $PluginStage -File -Recurse -Filter 'InstallShieldTransform.cs').FullName |
      Should -BeExactly (Join-Path $PluginStage 'Plugins/Installer.InstallShield/Source/Managed/InstallerInfrastructure/InstallShieldTransform.cs')
    $Fixture = Join-Path $TestDrive 'markers.exe'
    [IO.File]::WriteAllText($Fixture, 'MZ .wixburn InstallShield .WISE')
    Invoke-NativeProof -Path $Fixture -Family Burn -Detail Mismatch -Standalone | Should -BeExactly 'ok'
  }

  It 'matches the native parser for <Label>' -ForEach @(
    @{ Label = 'Burn attached MSI'; Family = 'Burn'; Detail = 'BurnMsi'; Catalog = 'GrammarlyAddInSetup6.8.263.exe'; Sha = 'DF9A7D7A30CB6D60D0C5EFC1AC052D664983F04C137A1BE43A477CD08660686C'; Field = 'InstallerType'; Expected = 'burn' }
    @{ Label = 'Wise direct .WISE MSI'; Family = 'Wise'; Detail = 'WiseMsi'; Catalog = 'TI-Connect-4.0.0.218.exe'; Sha = 'A418288D872E4A9FF130F0828541F27FDA0076C37F9F5BA4B8A87459991EBE67'; Field = 'ContainerRoute'; Expected = 'WiseSection/Msi' }
    @{ Label = 'WiseScript MSI prerequisite'; Family = 'Wise'; Detail = 'WiseMsi'; Catalog = 'NavigatorPlus-1.42-x86.exe'; Sha = 'CD1DF5C8CC990548D1E4C8EC5FD0DB12597C11C8D7F4E760287B08F5FA0716E7'; Field = 'WiseVariant'; Expected = 'WiseScript MSI prerequisite wrapper' }
    @{ Label = 'historical NE WiseScript'; Family = 'Wise'; Detail = 'Inspect'; Relative = 'Builders/Wise/ArchiveOrg/Extracted/DISK1/WISE5.EXE'; Sha = 'E54AEA1FD14C4DDFA6DD3B5E0BF0F34BC9207769DAA026C2E5D407B5D3975B31'; Field = 'ContainerRoute'; Expected = 'NewExecutable/WiseScript' }
    @{ Label = 'InstallShield Basic MSI with actions'; Family = 'InstallShield'; Detail = 'SelectedMsi'; Relative = 'Builders/InstallShield/2026R1/Differential/InstallScriptMSIScripted/setup.exe'; Sha = '3C3933ADC9AAE8A56D74EFA4DE7989E3080460250B5CAD7E3446EE8E5D8A0B4B'; Field = 'Variant'; Expected = 'Basic MSI' }
    @{ Label = 'InstallShield InstallScript MSI with actions'; Family = 'InstallShield'; Detail = 'SelectedMsi'; Relative = 'Builders/InstallShield/2026R1/Differential/InstallScriptMSIWithAction/setup.exe'; Sha = 'BF2D009F9AC77E87904ABC28BA8DB00A55E1F6169EEA0992C163CC2F124EB555'; Field = 'Variant'; Expected = 'InstallScript MSI' }
    @{ Label = 'InstallShield external InstallScript cabinet media'; Family = 'InstallShield'; Detail = 'Script'; Relative = 'Builders/InstallShield/11.5/Reference/DialogSamplerDefault/setup.exe'; Sha = '9F592BA27A79B32D11FAFA59FACBBEBDC9902410E37E2EAFA22E677FC33F47E6'; Field = 'ContainerFormat'; Expected = 'InstallShield External Media' }
    @{ Label = 'InstallShield PackageForTheWeb InstallScript'; Family = 'InstallShield'; Detail = 'Script'; Catalog = 'U90Ladder_6_6_45.exe'; Sha = '7B06DA2BEB9241DFFE8A84C4603B6A498037A8952BB79744860AA1B0C270765A'; Field = 'ContainerFormat'; Expected = 'PackageForTheWeb Cabinet' }
    @{ Label = 'InstallShield Advanced UI with InstallScript events'; Family = 'InstallShield'; Detail = 'Suite'; Catalog = 'SketchUpViewer-2022-0-316-108.exe'; Sha = '46428768419AB5A541F8ACBD1EBB546FC99323B2F34B86D91287A9E2E191C323'; Field = 'Variant'; Expected = 'Advanced UI' }
    @{ Label = 'InstallShield 3 engine without media'; Family = 'InstallShield'; Detail = 'Inspect'; Relative = 'Builders/InstallShield/3/ClassicMedia/setup32.exe'; Sha = '3AAA614FDF6986017CBE6ADE045D404F08872E6A90D6A0D54C30E438A2BDEE65'; Field = 'ContainerFormat'; Expected = 'InstallShield 3 Engine' }
  ) {
    $Fixture = Resolve-DumplingsTestFixturePath $(if ($Catalog) { Resolve-DumplingsTestFixtureCatalogPath -Name $Catalog } else { $Relative })
    if (-not (Test-Path -LiteralPath $Fixture -PathType Leaf)) {
      Set-ItResult -Skipped -Because "Missing offline fixture: $Fixture"
      return
    }
    if ($Sha) { (Get-DumplingsTestFixtureHash -Path $Fixture) | Should -BeExactly $Sha }
    $Direct = Invoke-NativeProof -Path $Fixture -Family $Family -Detail $Detail
    $Staged = Invoke-NativeProof -Path $Fixture -Family $Family -Detail $Detail -Standalone
    $Parsed = $Staged | ConvertFrom-Json -AsHashtable
    [Text.Json.Nodes.JsonNode]::DeepEquals([Text.Json.Nodes.JsonNode]::Parse($Direct), [Text.Json.Nodes.JsonNode]::Parse($Staged)) |
      Should -BeTrue -Because "$Label must preserve native evidence"
    $Parsed.Metadata[$Field] | Should -BeExactly $Expected
    if ($Detail -eq 'Suite') {
      $Parsed.Suite.ProductCode | Should -BeExactly '{29A129E0-9D13-44AF-A89A-E4CEFB491AF4}'
      $Parsed.Script.InstallEntryPoints | Should -Be @('CheckLanguage', 'SetLanguages')
    }
    if ($Detail -eq 'SelectedMsi') { $Parsed.EmbeddedScriptActions | Should -Contain 'CreateCboContents' }
  }
}
