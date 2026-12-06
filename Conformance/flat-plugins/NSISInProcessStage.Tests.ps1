#Requires -Version 7.4
# SPDX-License-Identifier: MIT

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares BeforeAll variables with It blocks at runtime.')]
param()

Describe 'Opt-in external in-process NSIS plugin' -Skip:(-not $IsWindows) {
  BeforeAll {
    $repo = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '../..')).FullName
    . (Join-Path $repo 'Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1')
    $build = Join-Path $repo 'Utilities/Testing/New-DumplingsPluginStage.ps1'
    $hostStage = (& $build -Destination (Join-Path $TestDrive 'standalone host') -Plugin Installer.MSI).FullName
    $externalStore = (& $build -Destination (Join-Path $TestDrive 'external nsis') -Plugin Installer.NSIS.InProcess).FullName
    $externalStage = Join-Path $externalStore 'Plugins/Installer.NSIS.InProcess'
    $manifest = Join-Path $externalStage 'Installer.NSIS.InProcess.psd1'
    $pwsh = Join-Path $PSHOME 'pwsh.exe'
  }

  It 'exports the family closure byte-for-byte on repeated exports' {
    $repeat = & $build -Destination (Join-Path $TestDrive 'repeated export') -Plugin Installer.NSIS.InProcess
    foreach ($root in $externalStore, $repeat.FullName) {
      & "$PSScriptRoot/Support/Assert-StoreExport.ps1" -CheckoutStore "$repo/Modules/Dumplings.Plugins" -Stage $root -Plugin Installer.NSIS.InProcess
    }
    { & $build -Destination $externalStore -Plugin Installer.NSIS.InProcess } | Should -Throw '*already exists*'
  }

  It 'does not include the optional parser when only the facade is selected' {
    $destination = Join-Path $TestDrive 'facade'
    $null = & $build -Destination $destination -Plugin Installer.NSIS
    Test-Path -LiteralPath "$destination/Plugins/Installer.NSIS.InProcess" | Should -BeFalse
  }

  It 'ships and lazily loads the NSIS command batch decoder and branch copier' {
    $fixture = Resolve-DumplingsTestFixturePath 'Installers/NSIS/GoTo.GoTo/4.19.1/GoToSetup-4.19.1.exe'
    if (-not (Test-Path -LiteralPath $fixture -PathType Leaf)) {
      Set-ItResult -Skipped -Because "Missing offline fixture: $fixture"
      return
    }
    (Get-DumplingsTestFixtureHash -Path $fixture) | Should -BeExactly '6EF77AB5904A7FEDDA696F54AA346BDE535537D85D9F09DC8A6C321CEE1BDF41'
    foreach ($asset in 'Source/Managed/NSIS/NsisEntryBatch.cs', 'Source/Managed/NSIS/NsisBranchCopy.cs') {
      $expectedHash = Get-DumplingsTestFixtureHash -Path (Join-Path $repo "Modules/Dumplings.Plugins/Plugins/Installer.NSIS.InProcess/$asset")
      (Get-DumplingsTestFixtureHash -Path (Join-Path $externalStage $asset)) | Should -BeExactly $expectedHash
    }
    $directResult = & $pwsh -NoProfile -NonInteractive -Command {
      param($Manifest, $Fixture)
      $ErrorActionPreference = 'Stop'
      $typeName = 'Dumplings.InstallerParsers.NSIS.NsisBranchCopy'
      $batchType = 'Dumplings.InstallerParsers.NSIS.NsisEntryBatch'
      Import-Module $Manifest
      $probe = Invoke-NSISInstallerCommand -Command Get-NSISProbe -Path $Fixture
      if ($probe.Applicability -ne 'match' -or ($typeName -as [type]) -or ($batchType -as [type])) { throw 'Probe must not load the command decoder or branch copier.' }
      $format = Invoke-NSISInstallerCommand -Command Get-NSISFormatInfo -Path $Fixture
      if (!$format.IsSupported -or !($batchType -as [type]) -or ($typeName -as [type])) { throw 'FormatInfo must load the command decoder without loading the branch copier.' }
      $info = Invoke-NSISInstallerCommand -Command Get-NSISInfo -Path $Fixture
      if (-not ([Management.Automation.PSTypeName]$typeName).Type) { throw 'Branching fixture did not load the managed copier.' }
      $info | ConvertTo-Json -Depth 100 -Compress
    } -args $manifest, $fixture
    $LASTEXITCODE | Should -Be 0
    ($directResult | ConvertFrom-Json).ParserVersionInfo.ExploredBranchCount | Should -Be 1
  }

  It 'calls native format and Electron Builder exports without a host or worker' {
    $fixture = Resolve-DumplingsTestFixturePath (Resolve-DumplingsTestFixtureCatalogPath 'Aircall-Workspace-1.15.13-x64.exe')
    if (-not (Test-Path -LiteralPath $fixture -PathType Leaf)) {
      Set-ItResult -Skipped -Because "Missing offline fixture: $fixture"
      return
    }
    (Get-DumplingsTestFixtureHash -Path $fixture) | Should -BeExactly 'A67781CE50012FBAD84CD884D402A15DE6C146B6DB7DD2D73D2BDEAC3C1DFC2F'
    $guard = Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Support/ChildProcessLimit.cs') -Destination $TestDrive -PassThru
    Push-Location -LiteralPath $externalStage
    try {
      $output = & $pwsh -NoProfile -NonInteractive -Command {
        param($Manifest, $Fixture, $Guard)
        $ErrorActionPreference = 'Stop'
        $env:PSModulePath = Join-Path $PSHOME 'Modules'
        Add-Type -Path $Guard
        [Dumplings.Conformance.ChildProcessLimit]::BlockInCurrentProcess()
        Import-Module -Name $Manifest
        $registryDescriptor = New-NSISFamilyPlugin
        $format = Invoke-NSISInstallerCommand -Command Get-NSISFormatInfo -Path $Fixture
        $test = Invoke-NSISInstallerCommand -Command Test-ElectronBuilder -Path $Fixture
        $info = Invoke-NSISInstallerCommand -Command Get-ElectronBuilderNSISInfo -Path $Fixture -Options @{ Architecture = 'x64' }
        try {
          $null = Invoke-NSISInstallerCommand -Command expand-nsisinstaller -Path $Fixture -Options @{ CollisionAction = 'Prompt'; DestinationPath = './prompt output' }
          throw 'Lowercase Expand unexpectedly accepted Prompt.'
        } catch {
          if ($_.Exception.Message -notlike '*noninteractive and does not accept CollisionAction Prompt*') { throw }
        }
        if (Test-Path -LiteralPath './prompt output') { throw 'The rejected Prompt request created output.' }
        if (Get-Module -All -Name PackageModule, InstallerParsers, InstallerBridge, InstallerFamilyRegistry, NSIS) {
          throw 'A host, worker, or private parser module escaped into the caller.'
        }
        @{
          FormatSupported   = $format.IsSupported
          IsElectronBuilder = $test
          Architecture      = $info.Architecture
          Version           = $info.DisplayVersion
          Operations        = @($registryDescriptor.Operations.Keys)
        } | ConvertTo-Json -Compress
      } -args $manifest, $fixture, $guard.FullName
      $LASTEXITCODE | Should -Be 0
    } finally {
      Pop-Location
    }
    $parsed = $output | ConvertFrom-Json
    $parsed.FormatSupported | Should -BeTrue
    $parsed.IsElectronBuilder | Should -BeTrue
    $parsed.Architecture | Should -BeExactly 'x64'
    $parsed.Version | Should -BeExactly '1.15.13'
    foreach ($operation in 'FormatInfo', 'Test-ElectronBuilder', 'ElectronBuilder') {
      $parsed.Operations | Should -Contain $operation
    }
  }

  It 'keeps the parser out of the host stage and reads MSI with no external plugin loaded' {
    (Get-ChildItem -LiteralPath (Join-Path $hostStage 'Plugins') -Directory | Sort-Object Name).Name | Should -Not -Contain 'Installer.NSIS.InProcess'
    $msi = Resolve-DumplingsTestFixturePath (Resolve-DumplingsTestFixtureCatalogPath 'ScreenToGif-2.43.2-x64.msi')
    if (-not (Test-Path -LiteralPath $msi -PathType Leaf)) {
      Set-ItResult -Skipped -Because "Missing offline fixture: $msi"
      return
    }
    $output = & $pwsh -NoProfile -NonInteractive -Command {
      param($Stage, $Fixture)
      $ErrorActionPreference = 'Stop'
      $null = & (Join-Path $Stage 'Import-Plugins.ps1') -Plugin Installer.MSI
      $family = & "$Stage/Plugins/Installer.MSI/Libraries/Installers/MsiHostFamily.ps1"
      $registry = New-InstallerFamilyRegistry -Plugin $family
      (Invoke-InstallerFamilyOperation $Fixture -Registry $registry).Result.DisplayVersion
    } -args $hostStage, $msi
    $LASTEXITCODE | Should -Be 0
    $output | Should -BeExactly '2.43.2'
  }

  It 'returns BongoCat evidence and extracts with child creation denied by Windows' {
    $fixture = Resolve-DumplingsTestFixturePath (Resolve-DumplingsTestFixtureCatalogPath 'BongoCat_1.1.0_x64-setup.exe')
    if (-not (Test-Path -LiteralPath $fixture -PathType Leaf)) {
      Set-ItResult -Skipped -Because "Missing offline fixture: $fixture"
      return
    }
    (Get-DumplingsTestFixtureHash -Path $fixture) | Should -BeExactly 'C83F2963CB38056273AA98731704C8DA650A4BB5BEBE4262B4887BA2DB76A935'
    $proof = Join-Path $PSScriptRoot 'Support/Invoke-NSISPluginProof.ps1'
    $externalOutput = New-Item -Path (Join-Path $TestDrive 'external caller location') -ItemType Directory
    Push-Location -LiteralPath $TestDrive
    try {
      $external = & $pwsh -NoProfile -NonInteractive -File $proof -Stage $hostStage -Fixture $fixture -WorkDirectory $externalOutput.FullName -ExternalManifest $manifest
      $LASTEXITCODE | Should -Be 0
    } finally {
      Pop-Location
    }

    $parsed = $external | ConvertFrom-Json -AsHashtable
    $parsed.ChildCreationError | Should -Be 1816
    $parsed.Evidence.Detect.Result.FirstHeaderSignatureRoute | Should -BeExactly 'standard'
    $parsed.Evidence.Auto.Candidates | Should -Be @('nsis')
    $parsed.Evidence.Inspect.Result.DisplayName | Should -BeExactly 'BongoCat'
    $parsed.Evidence.Inspect.Result.DisplayVersion | Should -BeExactly '1.1.0'
    $parsed.Expansion.Original | Should -BeExactly 'existing output'
    $parsed.Expansion.Payloads | Should -HaveCount 1
    $parsed.Expansion.Payloads[0].Path | Should -BeExactly 'payloads\bongo-cat (1).exe'
    $parsed.Expansion.Payloads[0].Length | Should -Be 9585664
    $parsed.Expansion.Payloads[0].Sha256 | Should -BeExactly '907C9756DBD050DC6EA0A73AC48BB7B4DD0D8F19345EEC8DC973BC793D51AA42'
    $parsed.SkippedCount | Should -Be 0
    $parsed.PromptFailure | Should -Match 'noninteractive and does not accept CollisionAction Prompt'
    $parsed.PromptCreatedDirectory | Should -BeFalse
    $parsed.LimitFailure | Should -Match 'maximum expanded-byte limit'
    $parsed.BoundedOutputExists | Should -BeFalse
  }

  It 'extracts an NSISBI payload from a caller-relative sidecar outside the installer directory' {
    $media = Join-Path (Get-DumplingsTestFixtureRoot) 'Builders/NSIS/3.03.1/ControlledMedia'
    $installer = Join-Path $media 'nsisbi-3.03.1-external.exe'
    $sidecar = Join-Path $media 'nsisbi-3.03.1-external.nsisbin'
    if (-not (Test-Path -LiteralPath $installer) -or -not (Test-Path -LiteralPath $sidecar)) {
      Set-ItResult -Skipped -Because "Missing controlled NSISBI fixture in $media"
      return
    }
    (Get-DumplingsTestFixtureHash -Path $installer) | Should -BeExactly '4B0E26431892E8DA329C560A4004CE75D07CF34A89FDDE0E24A0C763E1B0BE09'
    (Get-DumplingsTestFixtureHash -Path $sidecar) | Should -BeExactly 'B427D794256D18E6483FD778BBD5D8DEAE9790ADDF23CE545194ED1ABB6119C4'
    $work = New-Item -Path (Join-Path $TestDrive 'sidecar caller location') -ItemType Directory
    $fixture = Copy-Item -LiteralPath $installer -Destination (Join-Path $TestDrive 'sidecar loader.exe') -PassThru
    Copy-Item -LiteralPath $sidecar -Destination (Join-Path $work.FullName 'relocated data.nsisbin')
    $proof = Join-Path $PSScriptRoot 'Support/Invoke-NSISPluginProof.ps1'
    $output = & $pwsh -NoProfile -NonInteractive -File $proof -Stage $hostStage -Fixture $fixture.FullName -WorkDirectory $work.FullName -ExternalManifest $manifest -SidecarPath './relocated data.nsisbin'
    $LASTEXITCODE | Should -Be 0
    $parsed = $output | ConvertFrom-Json -AsHashtable
    $parsed.ChildCreationError | Should -Be 1816
    $parsed.Sidecar | Should -HaveCount 1
    $parsed.Sidecar[0].Path | Should -BeExactly (Join-Path $work.FullName 'sidecar output/payload.txt')
    $parsed.Sidecar[0].Content | Should -BeExactly 'controlled NSISBI payload'
  }
}
