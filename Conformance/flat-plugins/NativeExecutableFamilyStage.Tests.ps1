#Requires -Version 7.4
# SPDX-License-Identifier: MIT

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares BeforeAll variables with It blocks at runtime.')]
param()

Describe 'Opt-in native executable families and Tauri provider' -Skip:(-not $IsWindows) {
  BeforeAll {
    $Repo = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../..')).Path
    $Package = Join-Path $Repo 'Modules/Dumplings.Plugins'
    . (Join-Path $Package 'Tests/Support/TestFixture.ps1')
    $Build = Join-Path $Repo 'Utilities/Testing/New-DumplingsPluginStage.ps1'
    $Proof = Join-Path $PSScriptRoot 'Support/Invoke-NativeExecutableFamilyProof.ps1'
    $Pwsh = Join-Path $PSHOME 'pwsh.exe'
    $Toolkit = (& $Build -Destination (Join-Path $TestDrive 'toolkit') -Plugin Installer.Toolkit).FullName
    $Stages = @{}
    foreach ($Id in 'Installer.AKInstaller', 'Installer.InstallForge', 'Installer.InstallMate', 'Installer.MicaSetup', 'Installer.Kachina', 'Provider.Tauri') {
      $Stage = & $Build -Destination (Join-Path $TestDrive "original $Id") -Plugin $Id -IncludeCore:($Id -eq 'Provider.Tauri')
      $Stages[$Id] = Join-Path $TestDrive "relocated $Id"
      Move-Item -LiteralPath $Stage.FullName -Destination $Stages[$Id]
    }

    function Invoke-ExecutableProof ([hashtable]$Arguments) {
      $Output = & $Pwsh -NoProfile -NonInteractive -WorkingDirectory $TestDrive -File $Proof @Arguments 2>&1
      if ($LASTEXITCODE) { throw "Executable proof failed ($LASTEXITCODE): $($Output -join "`n")" }
      return , ([Text.Json.Nodes.JsonNode]::Parse(($Output -join "`n")))
    }
  }

  It 'stages <Id> with only explicit, independent entry points' -ForEach @(
    @{ Id = 'Installer.AKInstaller' }
    @{ Id = 'Installer.InstallForge' }
    @{ Id = 'Installer.InstallMate' }
    @{ Id = 'Installer.MicaSetup' }
    @{ Id = 'Installer.Kachina' }
    @{ Id = 'Provider.Tauri' }
  ) {
    $Stage = $Stages[$Id]
    $ModuleRoot = Join-Path $Stage "Plugins/$Id"
    & "$PSScriptRoot/Support/Assert-StoreExport.ps1" -CheckoutStore $Package -Stage $Stage -Plugin $Id
    $Owner = Import-PowerShellDataFile -LiteralPath "$ModuleRoot/Plugin.psd1"
    if ($Id -eq 'Provider.Tauri') {
      $Owner.Modules | Should -BeExactly 'Libraries/Installers/Tauri.psm1'
      $Owner.Runtime | Should -BeNullOrEmpty
    } else {
      $Manifest = Import-PowerShellDataFile -LiteralPath "$ModuleRoot/$Id.psd1"
      $Owner.Runtime | Should -BeExactly 'Runtime.ps1'
      $Manifest.PrivateData.DumplingsInstallerPlugin.ContractVersion | Should -Be 1
      $Manifest.PrivateData.DumplingsInstallerPlugin.Requires | Should -BeNullOrEmpty
      $Manifest.PrivateData.NativeParser.SupportsCollisionAction | Should -BeTrue
      $Manifest.FunctionsToExport | Should -BeExactly 'New-NativeInstallerFamilyPlugin'
      foreach ($Path in $Manifest.PrivateData.NativeParser.Imports) {
        Test-Path -LiteralPath (Join-Path $ModuleRoot $Path) -PathType Leaf | Should -BeTrue -Because $Path
      }
    }
    $PackagedFiles = (Get-ChildItem -LiteralPath $ModuleRoot -Recurse -File).Name
    $PackagedFiles | Should -Not -Contain 'Cli.ps1'
    $PackagedFiles | Should -Not -Contain 'InstallerBridge.psm1'
    $PackagedFiles | Should -Not -Contain 'InstallShieldTransform.cs'
  }

  It 'matches direct detection, metadata and extraction for <Case>' -ForEach @(
    @{
      Id = 'Installer.AKInstaller'; Family = 'akinstaller'; Case = 'AKInstaller native RC4/ZIP'
      Fixture = 'Installers/AKInstaller/AKApplications.AKInstaller/6.6.225/AKInstaller-6.6.225.exe'
      Selector = 'Tools/ToHex.exe'; Evidence = 'DisplayVersion'; Expected = '6.6.225'
      Sha256  = 'EF2D76C6F8B7F771C0030BA06A041C33CB7FAA8A45C2923D8DFC3FE310FB0BDA'
    }
    @{
      Id = 'Installer.AKInstaller'; Family = 'akinstaller'; Case = 'AKInstallerMSI nested MSI'
      Fixture = 'Installers/AKInstaller/AKApplications.AKInstallerMSI/5.6.700/AKInstallerMSI-5.6.700.exe'
      Selector = '*.msi'; Evidence = 'PrimaryNestedInstaller.Info.InstallerBuilder'; Expected = 'AKInstallerMSI'
      Sha256 = '6814D27FC70E081F54EF5A7BD9F3BAE85E709BECD7B6662BAF2E3C8FAD92BEC7'; Msi = $true
    }
    @{
      Id = 'Installer.InstallForge'; Family = 'installforge'; Case = 'InstallForge legacy CAB/ZIP'
      Fixture = 'Builders/InstallForge/2010-08-07/IFSetup.exe'; Selector = 'InstallForge.exe'
      Evidence = 'ContainerRoute'; Expected = 'CabinetZip'; Cabinet = $true
      Sha256        = '70571829B8AA41C6C4C44208B072DD57EE7DEF98E80DB06B32C7D9525EA24513'
      PayloadSha256 = 'DDC0999F02EBC6656258E2DC4CB08D715D860C5B3101FC3F71D401C32B935BB7'
    }
    @{
      Id = 'Installer.InstallForge'; Family = 'installforge'; Case = 'InstallForge modern resource/7z'
      Fixture = 'Builders/InstallForge/1.6.1/Controlled/Baseline.exe'; Selector = 'Probe.txt'
      Evidence = 'ContainerRoute'; Expected = 'Resource7z'
      Sha256        = '04EF98DB315933D719BA760443AAFC62E9B874B9F89FD8896023DCEF58A20DC8'
      PayloadSha256 = 'F4D8CB1A9B6840852795DCB037E63587CF9490B6FA308491BF9EAC07B02DE9A8'
    }
    @{
      Id = 'Installer.InstallMate'; Family = 'installmate'; Case = 'InstallMate TIZ1'
      Fixture = 'Installers/InstallMate/Wayback/20021206025851-tin2.exe'; Selector = 'Readme.rtf'
      Evidence = 'ArchiveInfo.Signature'; Expected = 'tiz1'
      Sha256 = 'FCDB6AF7745C6893C5D665B12A0E45DD1FA04B353C8B1DB1FCF4DCA5A352D636'
    }
    @{
      Id = 'Installer.MicaSetup'; Family = 'micasetup'; Case = 'MicaSetup managed WPF resources'
      Fixture = 'Installers/MicaSetup/MicaSetup/2.5.4/MicaSetup-v2.5.4.exe'; Selector = 'MICA.exe'
      Evidence = 'CanExpand'; Expected = 'true'
      Sha256 = '47BE125A67DABA58924FE581DCE87502C889B110F6CEC1446B4E7DCABF9748AC'
    }
    @{
      Id = 'Installer.Kachina'; Family = 'kachina'; Case = 'Kachina indexed records and XXH3'
      Fixture = 'Installers/Kachina/AkashaNavigator.AkashaNavigator/1.4.0/AkashaNavigator.Install.1.4.0.exe'; Selector = 'AkashaNavigator.exe'
      Evidence = 'FormatGeneration'; Expected = 'Indexed'
      Sha256 = 'F6A0826E59B87C80DBFAE33492A5560B3CC76A30FBC3C854478771D7CBB0629F'
    }
    @{
      Id = 'Provider.Tauri'; Case = 'Tauri application Brotli assets'
      Fixture = 'Builders/Tauri/v2.11.5/compressed/helloworld.exe'; Selector = 'index.html'
      Evidence = 'AssetCompression'; Expected = 'Brotli'
      Sha256 = '87952AF8D39C0C4049BA0E372F0F8F9B05EA22C23FD9E2F10D563F2E24E2883E'
    }
  ) {
    $FixturePath = Resolve-DumplingsTestFixturePath $Fixture
    if (-not (Test-Path -LiteralPath $FixturePath -PathType Leaf)) {
      Set-ItResult -Skipped -Because "Missing offline fixture: $FixturePath"
      return
    }
    (Get-DumplingsTestFixtureHash -Path $FixturePath) | Should -BeExactly $Sha256
    $ModuleRoot = Join-Path $Stages[$Id] "Plugins/$Id"
    $Manifest = Join-Path $ModuleRoot ($Id -eq 'Provider.Tauri' ? 'Plugin.psd1' : "$Id.psd1")
    $DirectWork = (New-Item -Path (Join-Path $TestDrive "$Case direct") -ItemType Directory).FullName
    $StagedWork = (New-Item -Path (Join-Path $TestDrive "$Case staged") -ItemType Directory).FullName
    $Common = @{ Manifest = $Manifest; Fixture = $FixturePath; Unrelated = $Pwsh; Selector = $Selector; Evidence = $Evidence }
    $Direct = Invoke-ExecutableProof ($Common + @{ SourceRoot = $Package; WorkDirectory = $DirectWork })
    $Staged = Invoke-ExecutableProof ($Common + @{ Toolkit = $Toolkit; WorkDirectory = $StagedWork })
    $Direct['Process'].ToString() | Should -Not -Be $Staged['Process'].ToString()
    $Direct['Matched'].ToString() | Should -BeExactly 'true'
    $Direct['Mismatch'].ToString() | Should -BeExactly 'true'
    $Staged['Matched'].ToString() | Should -BeExactly 'true'
    $Staged['Mismatch'].ToString() | Should -BeExactly 'true'
    $Staged['Evidence'].ToString() | Should -BeExactly $Expected
    if ($Id -eq 'Provider.Tauri') {
      $Staged['Family'] | Should -BeNullOrEmpty
      $Staged['Metadata']['Framework'].ToString() | Should -BeExactly 'Tauri'
      $Staged['Metadata']['FileKind'].ToString() | Should -BeExactly 'Executable'
    } else {
      $Staged['Family'].ToString() | Should -BeExactly $Family
      $Staged['Role'].ToString() | Should -BeExactly 'outer'
    }
    foreach ($Field in 'Metadata', 'Payloads', 'DiagnosticIds', 'Evidence') {
      [Text.Json.Nodes.JsonNode]::DeepEquals($Direct[$Field], $Staged[$Field]) | Should -BeTrue -Because $Field
    }
    $Staged['Payloads'].Count | Should -BeGreaterThan 0
    if ($PayloadSha256) { @($Staged['Payloads'] | ForEach-Object { $_['Hash'].ToString() }) | Should -Contain $PayloadSha256 }
    if ($Cabinet) {
      $Staged['ManagedCabinetLoaded'].ToString() | Should -BeExactly 'true'
      $Staged['CabinetAssembly'] | Should -BeNullOrEmpty
    }
    if ($Msi) { $Staged['MsiAssembly'].ToString() | Should -BeExactly (Join-Path $Stages[$Id] 'Plugins/Installer.MSI/Assets/Assemblies/Microsoft.Deployment.WindowsInstaller.dll') }
  }
}
