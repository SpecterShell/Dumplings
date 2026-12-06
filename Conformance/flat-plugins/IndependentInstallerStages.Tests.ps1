#Requires -Version 7.4
# SPDX-License-Identifier: MIT

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares BeforeAll variables with It blocks at runtime.')]
param()

Describe 'Independent Qt Installer Framework and Setup Factory plugins' -Skip:(-not $IsWindows) {
  BeforeAll {
    $Repo = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '../..')).FullName
    . (Join-Path $Repo 'Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1')
    $Build = Join-Path $Repo 'Utilities/Testing/New-DumplingsPluginStage.ps1'
    $HostStage = (& $Build -Destination (Join-Path $TestDrive 'toolkit host') -Plugin Installer.Toolkit).FullName
    $Proof = Join-Path $PSScriptRoot 'Support/Invoke-IndependentFamilyProof.ps1'
    $PowerShell = Join-Path $PSHOME 'pwsh.exe'
    $ExternalStages = @{}
    foreach ($Engine in 'QtInstallerFramework', 'SetupFactory') {
      $Id = "Installer.$Engine.InProcess"
      $Stage = & $Build -Destination (Join-Path $TestDrive "assembly $Engine") -Plugin $Id
      $ExternalStages[$Engine] = Join-Path $TestDrive "relocated $Engine"
      Move-Item -LiteralPath $Stage.FullName -Destination $ExternalStages[$Engine]
    }

    function Invoke-FamilyOracle ([string]$Engine, [string]$Action, [string]$FixturePath, [hashtable]$Options = @{}, [switch]$RawEntries, [switch]$ExpectFailure) {
      $Id = "Installer.$Engine.InProcess"
      $Manifest = Join-Path $ExternalStages[$Engine] "Plugins/$Id/$Id.psd1"
      $Argument = @{ Path = $FixturePath } + $Options
      if ($RawEntries) { $Argument.RawEntries = $true }
      $Serialized = ConvertTo-Json -InputObject $Argument -Compress
      $PSNativeCommandUseErrorActionPreference = $false
      $Output = & $PowerShell -NoProfile -NonInteractive -Command {
        param($Manifest, $Engine, $Action, $Argument)
        $ErrorActionPreference = 'Stop'
        $Module = Import-Module -Name $Manifest -PassThru
        $Descriptor = & $Module.ExportedCommands["New-${Engine}FamilyPlugin"]
        try { $Result = & $Descriptor.InvokeAction $Action (ConvertFrom-Json -InputObject $Argument -AsHashtable) }
        catch { $_.Exception.GetBaseException().Message; exit 1 }
        ConvertTo-Json -InputObject $Result -Depth 100 -Compress -WarningAction Stop
      } -args $Manifest, $Engine, $Action, $Serialized
      $LASTEXITCODE | Should -Be ([int][bool]$ExpectFailure) -Because ($Output -join "`n")
      $Output -join "`n"
    }

    function Get-PayloadSnapshot ([string]$Path) {
      @(Get-ChildItem -LiteralPath $Path -Recurse -File | Sort-Object FullName | ForEach-Object {
          @{
            Path   = [IO.Path]::GetRelativePath($Path, $_.FullName)
            Length = $_.Length
            Sha256 = (Get-FileHash -LiteralPath $_.FullName).Hash
          }
        })
    }

    function Assert-NoExtractionOutput ([string]$Path) {
      if (Test-Path -LiteralPath $Path -PathType Container) {
        Get-ChildItem -LiteralPath $Path -File -Recurse -Force | Should -BeNullOrEmpty
      }
    }
  }

  It 'stages <Engine> with its helper, README, license and notices, without a bridge or worker' -ForEach @(
    @{ Engine = 'QtInstallerFramework' }
    @{ Engine = 'SetupFactory' }
  ) {
    $Id = "Installer.$Engine.InProcess"
    $Stage = $ExternalStages[$Engine]
    $Module = Join-Path $Stage "Plugins/$Id"
    & "$PSScriptRoot/Support/Assert-StoreExport.ps1" -CheckoutStore "$Repo/Modules/Dumplings.Plugins" -Stage $Stage -Plugin $Id
    (Import-PowerShellDataFile -LiteralPath "$Module/Plugin.psd1").Dependencies | Should -Contain 'Installer.Toolkit'
    $Spec = Import-PowerShellDataFile -LiteralPath (Join-Path $Module "$Id.psd1")
    $Spec.PrivateData.DumplingsInstallerPlugin.Requires | Should -BeNullOrEmpty
    $Spec.FunctionsToExport | Should -BeExactly "New-${Engine}FamilyPlugin"
    foreach ($File in 'README.md', 'LICENSE', 'Assets/THIRD-PARTY-NOTICES.md', '../Installer.Toolkit/Invoke-IndependentInstallerCommand.ps1') {
      Test-Path -LiteralPath (Join-Path $Module $File) -PathType Leaf | Should -BeTrue -Because $File
    }
    (Get-ChildItem -LiteralPath $Stage -File -Recurse).Name | Should -Not -Contain 'Cli.ps1'
    (Get-ChildItem -LiteralPath $Stage -File -Recurse).Name | Should -Not -Contain 'InstallerBridge.psm1'
  }

  It 'matches direct-action detection, inspection and extraction for <FixtureName> with child creation denied' -ForEach @(
    @{
      Engine = 'QtInstallerFramework'; Alias = 'QtIFW'; Id = 'qt-installer-framework'
      FixtureName = 'qt-ifw-1.5.0.exe'; Selector = 'binarycreator.exe'; Sha256 = '4624E0569113A86C246BA313F97675EC4BDE301D18F5B056DD2719456728B6D9'
    }
    @{
      Engine = 'QtInstallerFramework'; Alias = 'Qt Installer Framework'; Id = 'qt-installer-framework'
      FixtureName = 'msys2-x86_64-latest.exe'; Selector = 'msys-2.0.dll'; Sha256 = '55B6A1A91FDF5D32AC6CE45ABD8224097E13E4B52E2713A847187C59EFE413BE'
      LocalSources = $true
    }
    @{
      Engine = 'SetupFactory'; Alias = 'SetupFactory'; Id = 'setup-factory'
      FixtureName = 'OutCALL-2.0.exe'; Selector = 'icudt53.dll'; RawSelector = 'irsetup.dat'
      Sha256 = '31E0D2F4C0D4C5104F6074BC29C035DAB85CECED07E762185113B4B82BF7A919'
    }
    @{
      Engine = 'SetupFactory'; Alias = 'Setup Factory'; Id = 'setup-factory'
      FixtureName = 'SetupFactory-3.1-builder.zip'; Selector = 'DEFAULT.SFP'; RawSelector = 'IRDATA.DAT'
    }
  ) {
    $Fixture = Resolve-DumplingsTestFixturePath (Resolve-DumplingsTestFixtureCatalogPath $FixtureName)
    if (-not (Test-Path -LiteralPath $Fixture -PathType Leaf)) {
      Set-ItResult -Skipped -Because "Missing offline fixture: $Fixture"
      return
    }
    if ($Sha256) { (Get-DumplingsTestFixtureHash -Path $Fixture) | Should -BeExactly $Sha256 }
    $Case = (New-Item -Path (Join-Path $TestDrive $FixtureName) -ItemType Directory).FullName
    if ($FixtureName -eq 'SetupFactory-3.1-builder.zip') {
      $Media = Join-Path $Case 'historical media'
      [IO.Compression.ZipFile]::ExtractToDirectory($Fixture, $Media)
      $Fixture = Join-Path $Media 'SETUP.EXE'
    }
    $Work = (New-Item -Path (Join-Path $Case 'external caller') -ItemType Directory).FullName
    $Oracle = (New-Item -Path (Join-Path $Case 'direct-action outputs') -ItemType Directory).FullName
    $Arguments = @{
      Manifest = Join-Path $ExternalStages[$Engine] "Plugins/Installer.$Engine.InProcess/Installer.$Engine.InProcess.psd1"
      Stage = $HostStage; Fixture = $Fixture; Family = $Alias; WorkDirectory = $Work; Selector = $Selector
    }
    if ($RawSelector) { $Arguments.RawSelector = $RawSelector }
    if ($LocalSources) {
      $Repository = Join-Path $Work 'local repository'
      $Component = (New-Item -Path (Join-Path $Repository 'Conformance.Extra') -ItemType Directory -Force).FullName
      $Content = (New-Item -Path (Join-Path $Case 'zip input') -ItemType Directory).FullName
      Set-Content -LiteralPath (Join-Path $Content 'conformance-payload.txt') -Value 'local Qt payload'
      $Archive = Join-Path $Component '1.0.0extra.zip'
      [IO.Compression.ZipFile]::CreateFromDirectory($Content, $Archive)
      Set-Content -LiteralPath (Join-Path $Repository 'Updates.xml') -Value '<Updates><PackageUpdate><Name>Conformance.Extra</Name><Version>1.0.0</Version><DownloadableArchives>extra.zip</DownloadableArchives></PackageUpdate></Updates>'
      $Package = Join-Path $Work 'explicit package.zip'
      Copy-Item -LiteralPath $Archive -Destination $Package
      $Arguments.LocalSources = $true
    }

    Push-Location -LiteralPath $Case
    try {
      $ExpectedInspect = [Text.Json.Nodes.JsonNode]::Parse((Invoke-FamilyOracle -Engine $Engine -Action "GetInfo" -FixturePath $Fixture))
      $ExpectedFormat = $null
      if ($Engine -eq 'QtInstallerFramework') {
        $ExpectedFormat = [Text.Json.Nodes.JsonNode]::Parse((Invoke-FamilyOracle -Engine $Engine -Action "GetFormatInfo" -FixturePath $Fixture))
      }
      $ExpandOptions = @{
        DestinationPath = Join-Path $Oracle 'installed files'; Name = $Selector; CollisionAction = 'Rename'; MaximumExpandedBytes = 64MB
      }
      $ExpectedInstalledCount = if ($LocalSources) { 1 } else { 2 }
      foreach ($Attempt in 1..$ExpectedInstalledCount) {
        $null = Invoke-FamilyOracle -Engine $Engine -Action "Expand" -FixturePath $Fixture -Options $ExpandOptions
      }
      if ($RawSelector) {
        $null = Invoke-FamilyOracle -Engine $Engine -Action "Expand" -FixturePath $Fixture -RawEntries -Options @{
          DestinationPath = Join-Path $Oracle 'raw entries'; Name = $RawSelector; MaximumExpandedBytes = 64MB
        }
      }
      if ($LocalSources) {
        $null = Invoke-FamilyOracle -Engine $Engine -Action "Expand" -FixturePath $Fixture -Options @{
          DestinationPath = Join-Path $Oracle 'local packages'; Name = 'conformance-payload.txt'
          RepositoryPath = $Repository; PackagePath = $Package; MaximumExpandedBytes = 64MB
        }
      }
      if ($FixtureName -eq 'SetupFactory-3.1-builder.zip') {
        $ExpectedLimitFailure = Invoke-FamilyOracle -Engine $Engine -Action "Expand" -FixturePath $Fixture -ExpectFailure -Options @{
          DestinationPath = Join-Path $Oracle 'bounded'; Name = $Selector; MaximumExpandedBytes = 1
        }
      }
      $Json = & $PowerShell -NoProfile -NonInteractive -File $Proof @Arguments
      if ($LASTEXITCODE) { throw "The in-process proof failed ($LASTEXITCODE) for $FixtureName." }
    } finally {
      Pop-Location
    }

    $Actual = [Text.Json.Nodes.JsonNode]::Parse($Json)
    $ProofResult = ConvertFrom-Json -InputObject $Json -AsHashtable
    $ProofResult.ChildCreationError | Should -Be 1816
    $ProofResult.Detection.Family | Should -BeExactly $Id
    $ProofResult.Detection.Applicability | Should -BeExactly 'match'
    $ProofResult.AutoCandidates | Should -Be @($Id)
    $ProofResult.Negative | Should -BeExactly 'mismatch'
    [Text.Json.Nodes.JsonNode]::DeepEquals($Actual['Inspection'], $ExpectedInspect) | Should -BeTrue
    if ($ExpectedFormat) {
      [Text.Json.Nodes.JsonNode]::DeepEquals($Actual['Detection']['Result'], $ExpectedFormat) | Should -BeTrue
      [Text.Json.Nodes.JsonNode]::DeepEquals($Actual['FormatInfo'], $ExpectedFormat) | Should -BeTrue
    }
    if (-not $LocalSources) {
      $ProofResult.PromptFailure | Should -Match 'noninteractive.+CollisionAction Prompt'
      $ProofResult.LimitFailure | Should -Match 'limit'
      Assert-NoExtractionOutput (Join-Path $Work 'bounded')
      if ($FixtureName -eq 'SetupFactory-3.1-builder.zip') {
        $ProofResult.LimitFailure | Should -BeExactly $ExpectedLimitFailure
        Assert-NoExtractionOutput (Join-Path $Oracle 'bounded')
      }
    }
    foreach ($Directory in (Get-ChildItem -LiteralPath $Oracle -Directory).Name | Where-Object { $_ -ne 'bounded' }) {
      $Expected = @(Get-PayloadSnapshot (Join-Path $Oracle $Directory))
      $ActualFiles = @(Get-PayloadSnapshot (Join-Path $Work $Directory))
      $Expected.Count | Should -BeGreaterThan 0
      if ($Directory -eq 'installed files') { $Expected.Count | Should -Be $ExpectedInstalledCount }
      if ($Directory -eq 'local packages') { $Expected.Count | Should -Be 2 }
      (Compare-Object -ReferenceObject $Expected -DifferenceObject $ActualFiles -Property Path, Length, Sha256) | Should -BeNullOrEmpty
    }
  }
}
