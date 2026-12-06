#Requires -Version 7.4
# SPDX-License-Identifier: MIT

Describe 'Independent partial-analysis service stage' {
  BeforeAll {
    $Root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
    . "$Root/Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1"
    $Stage = (& "$Root/Utilities/Testing/New-DumplingsPluginStage.ps1" -Destination "$TestDrive/partial stage" -Plugin WinGet.Analysis.Partial, Installer.MSI.InProcess).FullName
    $Pwsh = (Get-Process -Id $PID).Path
  }

  It 'loads only declared owners and injects a partial family without PackageModule' {
    $Json = & $Pwsh -NoProfile -NonInteractive -Command {
      param($Stage)
      $ErrorActionPreference = 'Stop'
      $null = & "$Stage/Import-Plugins.ps1" -Plugin WinGet.Analysis.Partial
      if (Get-Module PackageModule, MSI, WinGetManifestUpdate) { throw 'Unexpected umbrella or full-reader import.' }
      $Family = [pscustomobject]@{
        Id = 'msi'; Aliases = @(); Probe = { throw 'No full probe.' }; Operations = @{}
        PartialInspection = @{
          Fields = @('Properties')
          Invoke = {
            param($Stream, $Options)
            [pscustomobject]@{ Status = 'Complete'; Reason = $null; Diagnostic = $null; EvidenceOnly = $true; WholeFileVerified = $false; TransformsApplied = $false
              RequestedFields = [string[]]@('Properties'); ObtainedFields = [string[]]@('Properties'); UnavailableFields = [string[]]@()
              Metadata = @{ Properties = @{ ProductCode = 'fixture-product'; UpgradeCode = 'fixture-upgrade' } } 
            }
          }
        }
      }
      $Registry = New-InstallerFamilyRegistry -Plugin @($Family)
      $Service = New-WinGetPartialInstallerService -Registry $Registry -OpenStream { param($Uri) [IO.MemoryStream]::new([byte[]]@(1, 2, 3), $false) }
      $Result = & $Service.InspectPartial -Installer @{ InstallerType = 'msi'; InstallerUrl = 'https://example.test/fixture' }
      [ordered]@{ Status = $Result.Status; ProductCode = $Result.Metadata.ProductCode; WholeFileVerified = $Result.WholeFileVerified } | ConvertTo-Json -Compress
    } -args $Stage
    $LASTEXITCODE | Should -Be 0
    $Result = $Json | ConvertFrom-Json
    $Result.Status | Should -BeExactly 'Complete'
    $Result.ProductCode | Should -BeExactly 'fixture-product'
    $Result.WholeFileVerified | Should -BeFalse
  }

  It 'reads a pinned local MSI through the standalone family without loading native MSI or CAB assemblies' -Tag RealFixture {
    $Fixture = Resolve-DumplingsTestFixturePath -RelativePath (Resolve-DumplingsTestFixtureCatalogPath -Name 'ScreenToGif-2.43.2-x64.msi')
    if (!(Test-Path -LiteralPath $Fixture)) { Set-ItResult -Skipped -Because 'Pinned offline ScreenToGif fixture is unavailable.'; return }
    (Get-FileHash -LiteralPath $Fixture).Hash | Should -BeExactly '37AA0A58DAEAFBB068ED5039D93892399A25568610B63B7D1E6C3F007D10B8CC'
    $Json = & $Pwsh -NoProfile -NonInteractive -Command {
      param($Stage, $Fixture)
      $ErrorActionPreference = 'Stop'
      $null = & "$Stage/Import-Plugins.ps1" -Plugin WinGet.Analysis.Partial
      $Family = Import-InstallerFamilyPlugin -Path "$Stage/Plugins/Installer.MSI.InProcess/Installer.MSI.InProcess.psd1"
      $Service = New-WinGetPartialInstallerService -Registry (New-InstallerFamilyRegistry -Plugin @($Family))
      $Result = & $Service.InspectPartial -Installer @{ InstallerType = 'wix' } -Path $Fixture
      if ([AppDomain]::CurrentDomain.GetAssemblies().GetName().Name -match 'Deployment\.WindowsInstaller|Deployment\.Compression|WixToolset\.Dtf') { throw 'Unexpected native dependency.' }
      if (Get-Module PackageModule) { throw 'Unexpected umbrella bootstrap.' }
      [ordered]@{ Status = $Result.Status; ProductCode = $Result.Metadata.ProductCode; AvailableFields = $Result.AvailableFields; WholeFileVerified = $Result.WholeFileVerified } | ConvertTo-Json -Compress
    } -args $Stage, $Fixture
    $LASTEXITCODE | Should -Be 0
    $Result = $Json | ConvertFrom-Json
    $Result.Status | Should -BeExactly 'Complete'
    $Result.ProductCode | Should -Match '^\{[0-9A-F-]+\}$'
    $Result.AvailableFields | Should -BeExactly @('ProductCode', 'UpgradeCode')
    $Result.WholeFileVerified | Should -BeFalse
  }

  It 'matches full-parser manifest output after the complete cached MSI passes its hash check' -Tag RealFixture {
    $Fixture = Resolve-DumplingsTestFixturePath -RelativePath (Resolve-DumplingsTestFixtureCatalogPath -Name 'ScreenToGif-2.43.2-x64.msi')
    if (!(Test-Path -LiteralPath $Fixture)) { Set-ItResult -Skipped -Because 'Pinned offline ScreenToGif fixture is unavailable.'; return }
    $Hash = '37AA0A58DAEAFBB068ED5039D93892399A25568610B63B7D1E6C3F007D10B8CC'
    (Get-FileHash -LiteralPath $Fixture).Hash | Should -BeExactly $Hash
    $UpdateStage = (& "$Root/Utilities/Testing/New-DumplingsPluginStage.ps1" -Destination "$TestDrive/update stage" -Plugin WinGet.Analysis.Partial, WinGet.Update, Installer.MSI.InProcess).FullName
    $Json = & $Pwsh -NoProfile -NonInteractive -Command {
      param($Stage, $Fixture, $Hash)
      $ErrorActionPreference = 'Stop'
      $null = & "$Stage/Import-Plugins.ps1" -Plugin WinGet.Analysis.Partial, WinGet.Update
      $Family = Import-InstallerFamilyPlugin -Path "$Stage/Plugins/Installer.MSI.InProcess/Installer.MSI.InProcess.psd1"
      $Service = New-WinGetPartialInstallerService -Registry (New-InstallerFamilyRegistry -Plugin @($Family)) -OpenStream { throw 'A complete cached artifact must not open a remote stream.' }
      $Old = [ordered]@{ Architecture = 'x64'; InstallerType = 'wix'; Scope = 'machine'; InstallerUrl = 'https://example.test/old.msi'; InstallerSha256 = 'A' * 64
        ProductCode = '{11111111-1111-1111-1111-111111111111}'; AppsAndFeaturesEntries = @([ordered]@{ UpgradeCode = '{22222222-2222-2222-2222-222222222222}' }) 
      }
      $Model = New-WinGetManifestModel -PackageIdentifier 'Test.PartialReplay' -PackageVersion '0.0' -ManifestVersion '1.28.0' -InstallerDefaults ([ordered]@{}) -Installers @($Old) -DefaultLocalization ([ordered]@{ PackageLocale = 'en-US'; Publisher = 'Fixture'; PackageName = 'Partial fixture'; License = 'MIT'; ShortDescription = 'Static fixture comparison.' })
      $Entry = [ordered]@{ InstallerType = 'wix'; Architecture = 'x64'; InstallerUrl = 'https://example.test/current.msi'; InstallerSha256 = $Hash; ReleaseDate = '2026-12-05' }
      $Arguments = @{ Manifest = $Model; PackageVersion = '2.43.2'; InstallerEntries = @($Entry); InstallerAcquisitionPolicy = 'CachedOnly'; InstallerFiles = @{ $Entry.InstallerUrl = $Fixture }; Logger = {} }
      $Evidence = [Collections.Generic.List[object]]::new()
      $Partial = Update-WinGetManifest @Arguments -InstallerAnalysisMode Partial -Services @{ 'WinGet.Update.Partial' = $Service } -InstallerAnalysisEvidence $Evidence
      $Full = Update-WinGetManifest @Arguments
      $A = ConvertTo-Json -InputObject (ConvertTo-WinGetManifestYaml -Manifest $Partial) -Depth 30 -Compress
      $B = ConvertTo-Json -InputObject (ConvertTo-WinGetManifestYaml -Manifest $Full) -Depth 30 -Compress
      if ($Evidence.Count -ne 1 -or !$Evidence[0].ArtifactVerified) { throw 'The partial result was not bound to the verified artifact.' }
      [ordered]@{ ManifestEqual = $A -ceq $B; ProductCode = $Partial.Installers[0].ProductCode; UpgradeCode = $Partial.Installers[0].AppsAndFeaturesEntries[0].UpgradeCode; QualifiedFields = $Evidence[0].QualifiedFields } | ConvertTo-Json -Compress
    } -args $UpdateStage, $Fixture, $Hash
    $LASTEXITCODE | Should -Be 0
    $Result = $Json | ConvertFrom-Json
    $Result.ManifestEqual | Should -BeTrue
    $Result.ProductCode | Should -BeExactly '{42E304A1-A3D8-498B-847B-4A458B3160B0}'
    $Result.UpgradeCode | Should -BeExactly '{A995C821-0C7C-4BA3-8B9B-182B45E3BFD6}'
    $Result.QualifiedFields | Should -Contain 'ProductCode'
    $Result.QualifiedFields | Should -Contain 'AppsAndFeaturesEntries.UpgradeCode'
  }
}
