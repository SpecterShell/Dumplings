#Requires -Version 7.4
# SPDX-License-Identifier: MIT

Describe 'Standalone installer CLI' -Skip:(-not $IsWindows) {
  BeforeAll {
    $Repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
    . (Join-Path $Repo 'Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1')
    $Build = Join-Path $Repo 'Utilities/Testing/New-DumplingsPluginStage.ps1'
    $Stage = & $Build -Destination (Join-Path $TestDrive 'assembled') -Plugin Installer.Toolkit, Installer.MSIX, Installer.SevenZipSfx
    $CliName = 'Invoke-DumplingsInstaller.ps1'
    Copy-Item -LiteralPath (Join-Path $Repo "Toolkits/installer/$CliName") -Destination $Stage.FullName
    $Relocated = Join-Path $TestDrive 'relocated stage'
    [IO.Directory]::Move($Stage.FullName, $Relocated)
    $Cli = Join-Path $Relocated $CliName

    $Mixed = & $Build -Destination (Join-Path $TestDrive 'assembled backends') -IncludeCore `
      -Plugin Installer.NSIS, Installer.NSIS.InProcess, Installer.MSI.InProcess, Installer.MSIX
    $BackendStage = Join-Path $TestDrive 'relocated backends'
    [IO.Directory]::Move($Mixed.FullName, $BackendStage)
    $Preset = & "$Repo/Utilities/Testing/New-DumplingsTestPreset.ps1" -Path "$TestDrive/nsis.yaml" -Store @{ installed = $BackendStage } -Plugin Installer.MSI.InProcess, Installer.NSIS.InProcess

    $Parts = [IO.Directory]::CreateDirectory((Join-Path $TestDrive 'msix-parts')).FullName
    Set-Content -LiteralPath (Join-Path $Parts 'AppxManifest.xml') -Value @'
<Package xmlns="http://schemas.microsoft.com/appx/manifest/foundation/windows10">
  <Identity Name="Example.App" Publisher="CN=Example" Version="1.2.3.4" ProcessorArchitecture="x64" />
  <Properties><DisplayName>Example App</DisplayName><PublisherDisplayName>Example</PublisherDisplayName></Properties>
  <Dependencies><TargetDeviceFamily Name="Windows.Desktop" MinVersion="10.0.19041.0" MaxVersionTested="10.0.19041.0" /></Dependencies>
</Package>
'@
    Set-Content -LiteralPath (Join-Path $Parts '[Content_Types].xml') -Value '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types" />'
    Set-Content -LiteralPath (Join-Path $Parts 'AppxBlockMap.xml') -Value '<BlockMap xmlns="http://schemas.microsoft.com/appx/2010/blockmap" />'
    # Dummy signature bytes for the metadata hash, not an installable or signed package.
    [IO.File]::WriteAllBytes((Join-Path $Parts 'AppxSignature.p7x'), [byte[]](1, 2, 3, 4))
    $Package = Join-Path $TestDrive 'Example App.msix'
    [IO.Compression.ZipFile]::CreateFromDirectory($Parts, $Package)

    function Invoke-StandaloneCli {
      $PSNativeCommandUseErrorActionPreference = $false
      Push-Location $TestDrive
      try {
        $Output = @(& (Join-Path $PSHOME 'pwsh.exe') -NoProfile -NonInteractive -File $Cli @args 2>&1)
        [pscustomobject]@{ Code = $LASTEXITCODE; Output = $Output }
      } finally { Pop-Location }
    }

    function Invoke-WithImportGuard ([string[]]$Backend, [scriptblock]$Check) {
      $Paths = @{
        Bridge = 'Plugins/Installer.ParserBridge/Libraries/Infrastructure/InstallerBridge.psm1'
        Direct = 'Plugins/Installer.NSIS.InProcess/Installer.NSIS.InProcess.psm1'
        Manual = 'Import-Plugins.ps1'
      }
      $Original = @{}
      try {
        foreach ($Name in $Backend) {
          $File = Join-Path $BackendStage $Paths[$Name]
          $Original[$File] = [IO.File]::ReadAllBytes($File)
          [IO.File]::WriteAllText($File, ('throw "Backend guard: {0}"' -f $Name))
        }
        & $Check
      } finally {
        foreach ($File in $Original.Keys) { [IO.File]::WriteAllBytes($File, $Original[$File]) }
      }
    }
  }

  It 'lists only staged families and their declared operations' {
    $Run = Invoke-StandaloneCli
    $Run.Code | Should -Be 0 -Because ($Run.Output -join ' ')
    $Run.Output | Should -HaveCount 1
    $List = $Run.Output[0] | ConvertFrom-Json
    $List.Families.Id | Should -BeExactly @('msix', 'seven-zip-sfx')
    $List.Families[0].Operations | Should -BeExactly @('Detect', 'Inspect', 'InspectPartial')
    $List.Families[0].PartialFields | Should -BeExactly @('Manifest', 'PackageKind', 'SignatureSha256')
    $List.Families[1].Operations | Should -BeExactly @('Detect', 'Expand', 'Inspect')
    Get-ChildItem -LiteralPath (Join-Path $Relocated 'Plugins') -Name | Sort-Object |
      Should -BeExactly @('Content.Text', 'Installer.MSIX', 'Installer.SevenZipSfx', 'Installer.Toolkit')
    Test-Path -LiteralPath (Join-Path $Relocated 'Core') | Should -BeFalse
  }

  It 'detects a local package and inspects its metadata by family alias' {
    $Detect = Invoke-StandaloneCli -Operation Detect -Path $Package
    $Detect.Code | Should -Be 0 -Because ($Detect.Output -join ' ')
    ($Detect.Output[0] | ConvertFrom-Json).Candidates | Should -BeExactly @('msix')

    $Inspect = Invoke-StandaloneCli -Operation Inspect -Family appx -Path $Package
    $Inspect.Code | Should -Be 0 -Because ($Inspect.Output -join ' ')
    $Inspect.Output | Should -HaveCount 1
    $Record = $Inspect.Output[0] | ConvertFrom-Json
    $Record.Family | Should -BeExactly 'msix'
    $Record.Applicability | Should -BeExactly 'match'
    $Record.Result.Name | Should -BeExactly 'Example.App'
    $Record.Result.Version | Should -BeExactly '1.2.3.4'
    $Record.Result.InstallerType | Should -BeExactly 'msix'
  }

  It 'does not probe any other family on a named mismatch' {
    $Run = Invoke-StandaloneCli -Operation Inspect -Family 7zSfx -Path $Package
    $Run.Code | Should -Be 2 -Because ($Run.Output -join ' ')
    $Record = $Run.Output[0] | ConvertFrom-Json
    $Record.Applicability | Should -BeExactly 'mismatch'
    $Record.Evidence.Family | Should -BeExactly @('seven-zip-sfx')
    $Record.Candidates | Should -HaveCount 0
    $Record.Result | Should -BeNullOrEmpty
  }

  It 'rejects operations that the selected family does not declare' {
    $Run = Invoke-StandaloneCli -Operation Expand -Family msix -Path $Package
    $Run.Code | Should -Be 1 -Because ($Run.Output -join ' ')
    $Run.Output[0] | Should -BeOfType ([Management.Automation.ErrorRecord])
    $Run.Output[0].ToString() | Should -Match "does not support operation 'Expand'"
  }

  It 'does not let family options override the explicit input path' {
    $Run = Invoke-StandaloneCli -Operation Inspect -Family msix -Path $Package -OptionsJson '{"path":"other.msix"}'
    $Run.Code | Should -Be 1 -Because ($Run.Output -join ' ')
    $Run.Output[0].ToString() | Should -Match 'Specify the installer path with Path'
  }

  It 'lists native families by default without importing the facade or optional parser' {
    Invoke-WithImportGuard -Backend Bridge, Direct -Check {
      $Run = Invoke-StandaloneCli -StageRoot $BackendStage
      $Run.Code | Should -Be 0 -Because ($Run.Output -join ' ')
      ($Run.Output[0] | ConvertFrom-Json).Families.Id | Should -BeExactly @('chromium-setup', 'installshield', 'msi', 'msix')
    }
    Test-Path -LiteralPath (Join-Path $BackendStage 'Plugins/Installer.ParserWorker') | Should -BeFalse
  }

  It 'inspects genuine NSIS metadata with an explicit preset and no facade import' {
    $Fixture = Resolve-DumplingsTestFixturePath (Resolve-DumplingsTestFixtureCatalogPath 'BongoCat_1.1.0_x64-setup.exe')
    if (!(Test-Path -LiteralPath $Fixture -PathType Leaf)) {
      Set-ItResult -Skipped -Because "fixture is not cached: $Fixture"
      return
    }
    Get-DumplingsTestFixtureHash -Path $Fixture | Should -BeExactly 'C83F2963CB38056273AA98731704C8DA650A4BB5BEBE4262B4887BA2DB76A935'
    Invoke-WithImportGuard -Backend Bridge, Manual -Check {
      $ListRun = Invoke-StandaloneCli -StageRoot $BackendStage -PresetPath $Preset
      $ListRun.Code | Should -Be 0 -Because ($ListRun.Output -join ' ')
      $List = $ListRun.Output[0] | ConvertFrom-Json
      $List.Families.Id | Should -BeExactly @('msi', 'nsis')
      ($List.Families | Where-Object Id -EQ 'nsis').Operations | Should -Contain 'FormatInfo'

      $Run = Invoke-StandaloneCli -StageRoot $BackendStage -PresetPath $Preset -Operation Inspect -Family nullsoft -Path $Fixture
      $Run.Code | Should -Be 0 -Because ($Run.Output -join ' ')
      $Run.Output | Should -HaveCount 1
      $Record = $Run.Output[0] | ConvertFrom-Json
      $Record.Family | Should -BeExactly 'nsis'
      $Record.Result.DisplayName | Should -BeExactly 'BongoCat'
      $Record.Result.DisplayVersion | Should -BeExactly '1.1.0'
    }
  }

  It 'uses the bundled Core row loader without importing unselected backends or the standalone importer' {
    Invoke-WithImportGuard -Backend Bridge, Manual -Check {
      $Run = Invoke-StandaloneCli -StageRoot $BackendStage -PresetPath $Preset
      $Run.Code | Should -Be 0 -Because ($Run.Output -join ' ')
      $Run.Output | Should -HaveCount 1
      ($Run.Output[0] | ConvertFrom-Json).Families.Id | Should -BeExactly @('msi', 'nsis')
    }
    Test-Path -LiteralPath "$BackendStage/Core/Libraries/PluginStore.psm1" -PathType Leaf | Should -BeTrue
    Test-Path -LiteralPath "$BackendStage/Core/Libraries/Import-DumplingsPluginLoadPlan.ps1" -PathType Leaf | Should -BeTrue
  }

  It 'rejects mixed selection, the retired map, and stores outside the stage' {
    $Run = Invoke-StandaloneCli -StageRoot $BackendStage -PresetPath $Preset -Plugin Installer.MSIX
    $Run.Code | Should -Be 1
    ($Run.Output -join ' ') | Should -Match 'Specify Plugin or PresetPath, not both'

    $OldPreset = Join-Path $TestDrive 'retired-map.yaml'
    Set-Content -LiteralPath $OldPreset -Value "Version: 1`nInstances:`n  nsis: { Plugin: nsis }"
    $Run = Invoke-StandaloneCli -StageRoot $BackendStage -PresetPath $OldPreset
    $Run.Code | Should -Be 1
    ($Run.Output -join ' ') | Should -Match 'runner preset row sequence'

    $OtherPreset = & "$Repo/Utilities/Testing/New-DumplingsTestPreset.ps1" -Path "$TestDrive/other.yaml" -Store @{ other = $Relocated } -Plugin Installer.Toolkit
    $Run = Invoke-StandaloneCli -StageRoot $BackendStage -PresetPath $OtherPreset
    $Run.Code | Should -Be 1
    ($Run.Output -join ' ') | Should -Match 'outside StageRoot'
  }

  It 'rejects a request for the unselected NSIS family before its code loads' {
    Invoke-WithImportGuard -Backend Bridge, Direct -Check {
      $Run = Invoke-StandaloneCli -StageRoot $BackendStage -Operation Detect -Family nsis -Path $Package
      $Run.Code | Should -Be 1 -Because ($Run.Output -join ' ')
      ($Run.Output -join ' ') | Should -Match "Unknown installer family 'nsis'"
    }
  }

  It 'rejects selecting an optional GPL parser by the Plugin parameter' {
    Invoke-WithImportGuard -Backend Bridge, Direct -Check {
      $Run = Invoke-StandaloneCli -StageRoot $BackendStage -Plugin Installer.NSIS.InProcess
      $Run.Code | Should -Be 1 -Because ($Run.Output -join ' ')
      ($Run.Output -join ' ') | Should -Match 'preset passed to PresetPath'
    }
  }

  It 'combines MSI and MSIX native registrations without loading optional parsers' {
    Invoke-WithImportGuard -Backend Bridge, Direct -Check {
      $Run = Invoke-StandaloneCli -StageRoot $BackendStage -Plugin 'Installer.MSI.InProcess,Installer.MSIX'
      $Run.Code | Should -Be 0 -Because ($Run.Output -join ' ')
      ($Run.Output[0] | ConvertFrom-Json).Families.Id | Should -BeExactly @('chromium-setup', 'installshield', 'msi', 'msix')
    }
  }

  It 'discovers a new family only when the common owner includes an explicit native family manifest' {
    $MetadataStage = & $Build -Destination (Join-Path $TestDrive 'metadata stage') -Plugin Installer.Toolkit
    $FixtureRoot = [IO.Directory]::CreateDirectory((Join-Path $MetadataStage.FullName 'Plugins/Fixture.Installer')).FullName
    Set-Content -LiteralPath (Join-Path $FixtureRoot 'README.md') 'Offline installer conformance fixture'
    Set-Content -LiteralPath (Join-Path $FixtureRoot 'LICENSE') 'MIT'
    Set-Content -LiteralPath (Join-Path $FixtureRoot 'Plugin.psd1') -Value @'
@{
  Id = 'Fixture.Installer'
  Version = '1.0.0'
  Description = 'Offline installer conformance fixture'
  License = 'MIT'
  PowerShellVersion = '7.4'
  Dependencies = @('Installer.Toolkit')
  Modules = @()
}
'@
    Set-Content -LiteralPath (Join-Path $FixtureRoot 'Fixture.Installer.psm1') -Value @'
function New-FixtureInstaller {
  [CmdletBinding()]
  param($Configuration, $Services)
  @{
    Id = 'fixture-family'
    Aliases = @()
    Probe = { @{ Applicability = 'mismatch' } }
    Operations = @{ Inspect = {} }
  }
}
Export-ModuleMember -Function New-FixtureInstaller
'@
    $Run = Invoke-StandaloneCli -StageRoot $MetadataStage.FullName -Plugin Fixture.Installer
    $Run.Code | Should -Be 1 -Because ($Run.Output -join ' ')
    $Run.Output[0].ToString() | Should -Match "Installed plugin 'Fixture\.Installer' has no standalone installer family manifest"

    Set-Content -LiteralPath (Join-Path $FixtureRoot 'Fixture.Installer.psd1') -Value @'
@{
  RootModule = 'Fixture.Installer.psm1'
  ModuleVersion = '1.0.0'
  FunctionsToExport = @('New-FixtureInstaller')
  PrivateData = @{
    DumplingsInstallerPlugin = @{ ContractVersion = 1; Id = 'fixture-family'; Factory = 'New-FixtureInstaller' }
  }
}
'@
    $Run = Invoke-StandaloneCli -StageRoot $MetadataStage.FullName
    $Run.Code | Should -Be 0 -Because ($Run.Output -join ' ')
    ($Run.Output[0] | ConvertFrom-Json).Families.Id | Should -BeExactly @('fixture-family')
  }

  It 'extracts only a selected entry from a genuine Firefox 7-Zip SFX fixture' {
    $Fixture = Resolve-DumplingsTestFixturePath 'Installers/SevenZipSfx/Mozilla.Firefox/128.0/Firefox Installer.exe'
    if (!(Test-Path -LiteralPath $Fixture -PathType Leaf)) {
      Set-ItResult -Skipped -Because "fixture is not cached: $Fixture"
      return
    }
    Get-DumplingsTestFixtureHash -Path $Fixture | Should -BeExactly '1A78638132B94D3E4F9CF7EE5AF56D367AFD7F4CC6B76F287F32DFF2DA68071F'
    $Destination = Join-Path $TestDrive 'extracted'
    $Options = @{ DestinationPath = $Destination; Name = 'setup-stub.exe'; CollisionAction = 'Error' } | ConvertTo-Json -Compress
    $Run = Invoke-StandaloneCli -Operation Expand -Family 7zSfx -Path $Fixture -OptionsJson $Options
    $Run.Code | Should -Be 0 -Because ($Run.Output -join ' ')
    $Expected = Join-Path $Destination 'setup-stub.exe'
    ($Run.Output[0] | ConvertFrom-Json).Result | Should -BeExactly @($Expected)
    (Get-ChildItem -LiteralPath $Destination -File -Recurse).FullName | Should -BeExactly @($Expected)
  }
}
