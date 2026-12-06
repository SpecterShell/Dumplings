#Requires -Version 7.4
# SPDX-License-Identifier: MIT

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares BeforeAll variables with It blocks at runtime.')]
param()

Describe 'Standalone native install4j and InstallBuilder stages' -Skip:(-not $IsWindows) {
  BeforeAll {
    $Repo = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '../..')).FullName
    $Package = Join-Path $Repo 'Modules/Dumplings.Plugins'
    . (Join-Path $Package 'Tests/Support/TestFixture.ps1')
    $Build = Join-Path $Repo 'Utilities/Testing/New-DumplingsPluginStage.ps1'
    $Proof = Join-Path $PSScriptRoot 'Support/Invoke-NativeInstall4jInstallBuilderProof.ps1'
    $PowerShell = Join-Path $PSHOME 'pwsh.exe'
    $HostStage = (& $Build -Destination (Join-Path $TestDrive 'toolkit') -Plugin Installer.Toolkit).FullName
    $Stages = @{}
    foreach ($Family in 'Install4j', 'InstallBuilder') {
      $Stage = & $Build -Destination (Join-Path $TestDrive "new $Family") -Plugin "Installer.$Family"
      $Stages[$Family] = Join-Path $TestDrive "relocated $Family"
      Move-Item -LiteralPath $Stage.FullName -Destination $Stages[$Family]
    }
    $Mismatch = Join-Path $TestDrive 'unrelated with marker strings.exe'
    Copy-Item -LiteralPath $PowerShell -Destination $Mismatch
    $Stream = [IO.File]::Open($Mismatch, 'Append', 'Write')
    try { $Stream.Write([Text.Encoding]::ASCII.GetBytes("install4j`0i4jparams.conf`0")) }
    finally { $Stream.Dispose() }

    function Invoke-NativeFamilyProof ([hashtable]$Arguments) {
      $Output = & $PowerShell -NoProfile -NonInteractive -WorkingDirectory $TestDrive -File $Proof @Arguments 2>&1
      if ($LASTEXITCODE) { throw "Native parity proof failed ($LASTEXITCODE): $($Output -join "`n")" }
      return , ([Text.Json.Nodes.JsonNode]::Parse(($Output -join "`n")))
    }
  }

  It 'stages only Installer.<Family>, exact preload files, and the invoker and notices' -ForEach @(
    @{ Family = 'Install4j' }
    @{ Family = 'InstallBuilder' }
  ) {
    $Id = "Installer.$Family"
    $Stage = $Stages[$Family]
    $Module = Join-Path $Stage "Plugins/$Id"
    & "$PSScriptRoot/Support/Assert-StoreExport.ps1" -CheckoutStore $Package -Stage $Stage -Plugin $Id
    (Import-PowerShellDataFile -LiteralPath "$Module/Plugin.psd1").Runtime | Should -BeExactly 'Runtime.ps1'
    $Manifest = Import-PowerShellDataFile -LiteralPath (Join-Path $Module "$Id.psd1")
    $Manifest.FunctionsToExport | Should -BeExactly 'New-NativeInstallerFamilyPlugin'
    $Manifest.PrivateData.DumplingsInstallerPlugin.ContractVersion | Should -Be 1
    $Manifest.PrivateData.DumplingsInstallerPlugin.Requires | Should -BeNullOrEmpty
    foreach ($File in @($Manifest.PrivateData.NativeParser.Imports) + @($Manifest.RootModule, '../Installer.Toolkit/Invoke-IndependentInstallerCommand.ps1', 'LICENSE', 'NOTICE')) {
      Test-Path -LiteralPath (Join-Path $Module $File) -PathType Leaf | Should -BeTrue -Because $File
    }
    $StageFiles = (Get-ChildItem -LiteralPath $Module -Recurse -File).Name
    $StageFiles | Should -Not -Contain 'Cli.ps1'
    $StageFiles | Should -Not -Contain 'InstallerBridge.psm1'
    $StageFiles | Should -Not -Contain $(if ($Family -eq 'Install4j') { 'InstallBuilder.psm1' } else { 'Install4j.psm1' })
  }

  It 'matches direct structure, full aggregate, and extracted bytes for <FixtureName>' -ForEach @(
    @{
      Family = 'Install4j'; FixtureName = 'install4j_windows_3_2_5.exe'; Version = '3.2.5'; Generation = '3'; Selector = 'README.txt'
      Sha256 = '857D287A33DF10B541C8CC0B3881760EE086001C4095819976318B972C32C344'
    }
    @{
      Family = 'Install4j'; FixtureName = 'install4j_windows-x64_9_0_7.exe'; Version = '9.0.7'; Generation = '9'; Selector = 'README.txt'
      Sha256 = '278A535E45D356DCA30E2D95C4A3118F60576ABF11B40E3168D952CD27F5B50D'; RequiresSharpCompress = $true
    }
    @{
      Family = 'InstallBuilder'; FixtureName = 'installbuilder-3.6.0-windows-installer.exe'; Version = '3.6.0'; Generation = 'LegacyMetakit'; Selector = 'demo/docs/license.txt'
      Sha256 = '8A74835E0693945281739841D53D6890F147A8CEF2FEC03714B9D903ECB2F9ED'
    }
    @{
      Family = 'InstallBuilder'; FixtureName = 'installbuilder-enterprise-8.2.0-windows-installer.exe'; Version = '8.2.0'; Generation = 'CookFS2'; Selector = 'demo/docs/license.txt'
      Sha256 = '92CF98DC56AF7631D237CC41A83DB1660D9A66657BD7DCB9DFA29F6205C563F7'; RequiresSharpCompress = $true
      PayloadSha256 = '0B8F88B94EACB00C34B77BFCE908DDDBC2AA7719FF0AEBA42D01025E206D8429'
    }
  ) {
    $Fixture = Resolve-DumplingsTestFixturePath (Resolve-DumplingsTestFixtureCatalogPath $FixtureName)
    if (-not (Test-Path -LiteralPath $Fixture -PathType Leaf)) {
      Set-ItResult -Skipped -Because "Missing offline fixture: $Fixture"
      return
    }
    (Get-DumplingsTestFixtureHash -Path $Fixture) | Should -BeExactly $Sha256
    $StageRoot = Join-Path $Stages[$Family] "Plugins/Installer.$Family"
    $Manifest = Join-Path $StageRoot "Installer.$Family.psd1"
    $DirectWork = Join-Path $TestDrive "$FixtureName direct"
    $StagedWork = Join-Path $TestDrive "$FixtureName staged"
    foreach ($Work in $DirectWork, $StagedWork) {
      $Collision = Join-Path -Path $Work -ChildPath 'payloads' -AdditionalChildPath $Selector
      $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Collision))
      Set-Content -LiteralPath $Collision -Value 'existing output' -NoNewline
    }

    $Parameters = @{ Manifest = $Manifest; Fixture = $Fixture; Mismatch = $Mismatch; Selector = $Selector }
    $Direct = Invoke-NativeFamilyProof ($Parameters + @{ PackageRoot = $Package; WorkDirectory = $DirectWork })
    $Staged = Invoke-NativeFamilyProof ($Parameters + @{ HostStage = $HostStage; WorkDirectory = $StagedWork })
    $Direct['Process'].ToString() | Should -Not -Be $Staged['Process'].ToString()
    $Direct['Detect'].GetValue[bool]() | Should -BeTrue
    $Direct['Mismatch'].GetValue[bool]() | Should -BeFalse
    $Staged['Detect'].ToString() | Should -BeExactly 'match'
    $Staged['Mismatch'].ToString() | Should -BeExactly 'mismatch'
    $Staged['Role'].ToString() | Should -BeExactly 'outer'
    $Staged['Family'].ToString() | Should -BeExactly $Family.ToLowerInvariant()
    $Staged['Inspect']['FormatGeneration'].ToString() | Should -BeExactly $Generation
    $Staged['Inspect']['DisplayVersion'].ToString() | Should -BeLike "$Version*"
    if ($Family -eq 'Install4j') {
      $Direct['LegacyMarkerMatch'].GetValue[bool]() | Should -BeTrue
      $Staged['Inspect']['MediaType'].ToString() | Should -BeExactly 'WindowsSetupExecutable'
      $Staged['Inspect']['LauncherRoute'].ToString() | Should -Not -BeNullOrEmpty
    } else {
      $Staged['Inspect']['MetakitLayouts'].Count | Should -BeGreaterThan 0
    }
    foreach ($Property in 'Inspect', 'ExpansionReturn', 'Payloads') {
      [Text.Json.Nodes.JsonNode]::DeepEquals($Direct[$Property], $Staged[$Property]) | Should -BeTrue -Because $Property
    }
    $Staged['Payloads'].Count | Should -BeGreaterThan 1
    (Get-Content -LiteralPath (Join-Path -Path $StagedWork -ChildPath 'payloads' -AdditionalChildPath $Selector) -Raw) | Should -BeExactly 'existing output'
    if ($PayloadSha256) { @($Staged['Payloads'] | ForEach-Object { $_['Sha256'].ToString() }) | Should -Contain $PayloadSha256 }
    if ($RequiresSharpCompress) {
      $Assembly = 'Installer.Toolkit/Assets/Assemblies/SharpCompress.dll'
      $Direct['ArchiveAssembly'].ToString() | Should -BeExactly (Join-Path $Package "Plugins/$Assembly")
      $Staged['ArchiveAssembly'].ToString() | Should -BeExactly (Join-Path $Stages[$Family] "Plugins/$Assembly")
    }
  }
}
