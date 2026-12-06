#Requires -Version 7.4
# SPDX-License-Identifier: MIT

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares BeforeAll variables with It blocks at runtime.')]
param()

Describe 'Standalone Actual Installer and InstallAnywhere plugins' -Skip:(-not $IsWindows) {
  BeforeAll {
    $Repo = (Resolve-Path -LiteralPath "$PSScriptRoot/../..").Path
    $PackageModule = Join-Path $Repo 'Modules/Dumplings.Plugins'
    . (Join-Path $PackageModule 'Tests/Support/TestFixture.ps1')
    $Build = Join-Path $Repo 'Utilities/Testing/New-DumplingsPluginStage.ps1'
    $Proof = Join-Path $PSScriptRoot 'Support/Invoke-NativeZipFamilyProof.ps1'
    $Pwsh = Join-Path $PSHOME 'pwsh.exe'
    $Toolkit = (& $Build -Destination (Join-Path $TestDrive 'toolkit') -Plugin Installer.Toolkit).FullName
    $Plugins = @{}
    foreach ($Family in 'ActualInstaller', 'InstallAnywhere') {
      $Id = "Installer.$Family"
      $Stage = & $Build -Destination (Join-Path $TestDrive "$Family stage") -Plugin $Id
      $Plugins[$Family] = Join-Path $Stage.FullName "Plugins/$Id"
    }

    $ActualZip = Resolve-DumplingsTestFixturePath 'Installers/ActualInstaller/Wayback/20200715220806-aisetup.exe'
    $FlowJo = Resolve-DumplingsTestFixturePath (Resolve-DumplingsTestFixtureCatalogPath 'FlowJo-Win64-10.10.0.exe')

    $Zip = Join-Path $TestDrive 'unrelated.zip'
    $Archive = [IO.Compression.ZipFile]::Open($Zip, 'Create')
    try {
      $Entries = @{
        'aisetup.ini'           = "[Setup]`nAppName=Unrelated archive"
        'InstallScript.iap_xml' = '<project><name>Unrelated archive</name></project>'
      }
      foreach ($Entry in $Entries.GetEnumerator()) {
        $Writer = [IO.StreamWriter]::new($Archive.CreateEntry($Entry.Key).Open())
        try { $Writer.Write($Entry.Value) } finally { $Writer.Dispose() }
      }
    } finally { $Archive.Dispose() }
    $Unrelated = Join-Path $TestDrive 'unrelated overlay.exe'
    [IO.File]::Copy($Pwsh, $Unrelated)
    $Source = [IO.File]::OpenRead($Zip)
    try {
      $Destination = [IO.File]::Open($Unrelated, 'Append')
      try { $Source.CopyTo($Destination) } finally { $Destination.Dispose() }
    } finally { $Source.Dispose() }

    function Invoke-FamilyProof ([hashtable]$Arguments) {
      $Output = & $Pwsh -NoProfile -NonInteractive -WorkingDirectory $TestDrive -File $Proof @Arguments 2>&1
      $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
      $Output -join "`n"
    }
  }

  It 'stages only <Family> and its declared dependencies' -ForEach @(
    @{ Family = 'ActualInstaller' }
    @{ Family = 'InstallAnywhere' }
  ) {
    $Id = "Installer.$Family"
    $Plugin = $Plugins[$Family]
    $Stage = Split-Path -Parent (Split-Path -Parent $Plugin)
    & "$PSScriptRoot/Support/Assert-StoreExport.ps1" -CheckoutStore $PackageModule -Stage $Stage -Plugin $Id
    (Get-ChildItem -LiteralPath "$Plugin/Libraries/Installers" -Filter '*.psm1' -File).Name | Should -BeExactly "$Family.psm1"
    (Import-PowerShellDataFile -LiteralPath "$Plugin/Plugin.psd1").Runtime | Should -BeExactly 'Runtime.ps1'
    $Spec = Import-PowerShellDataFile -LiteralPath (Join-Path $Plugin "$Id.psd1")
    foreach ($Dependency in $Spec.PrivateData.NativeParser.Imports) {
      Test-Path -LiteralPath (Join-Path $Plugin $Dependency) -PathType Leaf | Should -BeTrue
    }
    foreach ($File in 'LICENSE', 'NOTICE', "$Id.psm1", '../Installer.Toolkit/Invoke-IndependentInstallerCommand.ps1') {
      Test-Path -LiteralPath (Join-Path $Plugin $File) -PathType Leaf | Should -BeTrue
    }
    (Get-ChildItem -LiteralPath $Plugin -File -Recurse).Name | Should -Not -Contain 'Cli.ps1'
    (Get-ChildItem -LiteralPath $Plugin -File -Recurse).Name | Should -Not -Contain 'InstallerBridge.psm1'
  }

  It 'matches direct detection, inspection, and extraction for <FixtureName>' -ForEach @(
    @{
      Family = 'ActualInstaller'; FamilyId = 'actual-installer'; FixtureName = '20131116064642-aisetup.exe'
      Selector = 'AInstaller.exe'; Product = 'Actual Installer'; Version = '5.2'; Cabinet = $true
      Hash = 'AD774D2D0A55584BEA76666DCAA9FE7216572B86FEF3C6B7AFEEF837E341BAC8'
    }
    @{
      Family = 'ActualInstaller'; FamilyId = 'actual-installer'; FixtureName = '20200715220806-aisetup.exe'
      Selector = 'Uninstall.exe'; Product = 'Actual Installer'; Version = '8.0'
      Hash = '974CFD69CDB321B449E0E7D1E2890D7B132997905E2C9714651B4F2D0C51D4D7'
    }
    @{
      Family = 'InstallAnywhere'; FamilyId = 'install-anywhere'; FixtureName = 'FlowJo-Win64-10.10.0.exe'
      Selector = 'InstallerData/Execute.zip'; Product = 'FlowJo 10.10.0'; Version = '10.10.0.0'
      Hash = '21A228EB68A77E0714EE620BEABD026325EB7FB5DB6E336ACAB13AEFF3F1FC8A'
    }
  ) {
    $IsActual = $Family -ceq 'ActualInstaller'
    $Fixture = if ($IsActual) { Resolve-DumplingsTestFixturePath "Installers/ActualInstaller/Wayback/$FixtureName" } else { $FlowJo }
    $Other = $IsActual ? $FlowJo : $ActualZip
    if (-not (Test-Path -LiteralPath $Fixture -PathType Leaf) -or -not (Test-Path -LiteralPath $Other -PathType Leaf)) {
      Set-ItResult -Skipped -Because "Missing offline fixture: $Fixture or $Other"
      return
    }
    (Get-DumplingsTestFixtureHash -Path $Fixture) | Should -BeExactly $Hash
    $Case = Join-Path $TestDrive ([IO.Path]::GetFileNameWithoutExtension($FixtureName))
    $DirectRoot = Join-Path $Case 'direct'
    $StagedRoot = Join-Path $Case 'staged'
    foreach ($Work in $DirectRoot, $StagedRoot) {
      $Existing = Join-Path $Work "payloads/$Selector"
      $null = New-Item -Path (Split-Path -Parent $Existing) -ItemType Directory
      Set-Content -LiteralPath $Existing -Value 'existing output' -NoNewline
    }
    $Plugin = $Plugins[$Family]
    $Arguments = @{
      Manifest = Join-Path $Plugin "Installer.$Family.psd1"
      Fixture = $Fixture; UnrelatedOverlay = $Unrelated; OtherFamilyFixture = $Other; Selector = $Selector
    }
    $Direct = Invoke-FamilyProof -Arguments ($Arguments + @{ SourceRoot = $PackageModule; WorkDirectory = $DirectRoot })
    $Staged = Invoke-FamilyProof -Arguments ($Arguments + @{ ToolkitStage = $Toolkit; WorkDirectory = $StagedRoot })
    $Expected = $Direct | ConvertFrom-Json -AsHashtable
    $Actual = $Staged | ConvertFrom-Json -AsHashtable

    $Expected.ValidProbe | Should -BeTrue
    $Expected.HasZipOverlay | Should -BeTrue
    $Expected.UnrelatedProbe | Should -BeFalse
    $Expected.OtherFamilyProbe | Should -BeFalse
    $Actual.Named.Applicability | Should -BeExactly 'match'
    $Actual.Named.Family | Should -BeExactly $FamilyId
    $Actual.Auto.Candidates | Should -Be @($FamilyId)
    $Actual.Unrelated.Applicability | Should -BeExactly 'mismatch'
    $Actual.OtherFamily.Applicability | Should -BeExactly 'mismatch'
    $Actual.Metadata.DisplayName | Should -BeExactly $Product
    $Actual.Metadata.DisplayVersion | Should -BeExactly $Version
    $Actual.ArchiveAssembly | Should -BeExactly (Join-Path (Split-Path -Parent $Plugin) 'Installer.Toolkit/Assets/Assemblies/SharpCompress.dll')
    if ($Cabinet) {
      $Actual.ManagedCabinetLoaded | Should -BeTrue
      $Actual.CabinetAssembly | Should -BeNullOrEmpty
    }
    $Actual.ExistingOutput | Should -BeExactly 'existing output'
    $Actual.Payloads | Should -HaveCount 1
    $Actual.Payloads[0].Path | Should -Match ' \(1\)\.[^\\/]+$'

    $ExpectedJson = [Text.Json.Nodes.JsonNode]::Parse($Direct)
    $ActualJson = [Text.Json.Nodes.JsonNode]::Parse($Staged)
    foreach ($Field in 'Metadata', 'Payloads') {
      [Text.Json.Nodes.JsonNode]::DeepEquals($ActualJson[$Field], $ExpectedJson[$Field]) | Should -BeTrue -Because "$Field must match the direct parser"
    }
  }
}
