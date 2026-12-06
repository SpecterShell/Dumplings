#Requires -Version 7.4
# SPDX-License-Identifier: MIT

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares BeforeAll variables with It blocks at runtime.')]
param()

Describe 'Standalone CreateInstall, DeployMaster, Paquet Builder and InstallAware plugins' -Skip:(-not $IsWindows) {
  BeforeAll {
    $Repo = (Resolve-Path -LiteralPath "$PSScriptRoot/../..").Path
    $Package = Join-Path $Repo 'Modules/Dumplings.Plugins'
    . (Join-Path $Package 'Tests/Support/TestFixture.ps1')
    $Build = Join-Path $Repo 'Utilities/Testing/New-DumplingsPluginStage.ps1'
    $ProcessLimit = Join-Path $PSScriptRoot 'Support/ChildProcessLimit.cs'
    $Pwsh = Join-Path $PSHOME 'pwsh.exe'
    $Toolkit = (& $Build -Destination (Join-Path $TestDrive 'toolkit') -Plugin Installer.Toolkit).FullName
    $Stages = @{}
    foreach ($Family in 'CreateInstall', 'DeployMaster', 'PaquetBuilder', 'InstallAware') {
      $Stages[$Family] = (& $Build -Destination (Join-Path $TestDrive "$Family stage") -Plugin "Installer.$Family").FullName
    }

    # Like the InstallAware parser's synthetic archive, these contain the same static
    # payload but use a project filename or a generic data entry in the 7z header.
    $SyntheticArchives = @{
      'installaware-project.exe' = 'N3q8ryccAAQQgtW8GQAAAAAAAABqAAAAAAAAAJEQqUkBABTvu79NWiBzeW50aGV0aWMgc2V0dXAAAQQGAAEJGQAHCwEAASEhAQAMFQAICgEliOZUAAAFARkMAAAAAAAAAAAAAAAAESUARQB4AGEAbQBwAGwAZQBfAFMAZQB0AHUAcAAuAG0AaQBhAAAAFAoBALa5/FNLEN0BFQYBACAAAAAAAA=='
      'generic-data-overlay.exe' = 'N3q8ryccAATkY7dUGQAAAAAAAABqAAAAAAAAABoPt5IBABTvu79NWiBzeW50aGV0aWMgc2V0dXAAAQQGAAEJGQAHCwEAASEhAQAMFQAICgEliOZUAAAFARkMAAAAAAAAAAAAAAAAESUAZABhAHQAYQAvAGQAbwBjAHUAbQBlAG4AdAAuAHQAeAB0AAAAFAoBALa5/FNLEN0BFQYBACAAAAAAAA=='
    }
    foreach ($Entry in $SyntheticArchives.GetEnumerator()) {
      $Path = Join-Path $TestDrive $Entry.Key
      [IO.File]::Copy($Pwsh, $Path)
      $Stream = [IO.File]::Open($Path, 'Append')
      try { $Stream.Write([Convert]::FromBase64String($Entry.Value)) } finally { $Stream.Dispose() }
    }
    $Unrelated = Join-Path $TestDrive 'generic-data-overlay.exe'

    function Invoke-LegacyFamilyProof (
      [string]$Manifest, [string]$Fixture, [string]$Selector, [string]$Directory, [switch]$Direct
    ) {
      $null = New-Item -Path $Directory -ItemType Directory
      $Output = & $Pwsh -NoProfile -NonInteractive -WorkingDirectory $TestDrive -Command {
        param ($Manifest, $Fixture, $Negative, $Selector, $OutputRoot, $Package, $Toolkit, $ProcessLimit, $Mode)
        $ErrorActionPreference = 'Stop'
        $ProgressPreference = 'SilentlyContinue'
        Set-Location -LiteralPath $OutputRoot
        $Spec = (Import-PowerShellDataFile -LiteralPath $Manifest).PrivateData.NativeParser
        $Options = @{ DestinationPath = './payloads'; Name = $Selector; MaximumExpandedBytes = 32MB }
        $Snapshot = @{ ProcessId = $PID }

        if ($Mode -eq 'Direct') {
          $Sources = & (Join-Path $Package '../../Conformance/flat-plugins/Support/Get-StageCheckoutSources.ps1') -Manifest $Manifest -PackageRoot $Package
          foreach ($Import in $Spec.Imports) { Import-Module $Sources[$Import] -DisableNameChecking }
          $ModuleName = $Spec.Module -ceq 'InstallAwarePlugin' ? 'InstallAware' : $Spec.Module
          $Probe = $ModuleName -ceq 'InstallAware' ? 'Test-InstallAware' : $Spec.Probe
          $Module = Import-Module $Sources["Libraries/Installers/$ModuleName.psm1"] -PassThru -DisableNameChecking
          $Snapshot.Match = & $Module.ExportedFunctions[$Probe] -Path $Fixture
          $Snapshot.Mismatch = & $Module.ExportedFunctions[$Probe] -Path $Negative
          $Snapshot.Metadata = & $Module.ExportedFunctions[$Spec.Inspect] -Path $Fixture
          $Files = @(& $Module.ExportedFunctions[$Spec.Expand] -Path $Fixture @Options -CollisionAction Rename)
        } else {
          Add-Type -LiteralPath $ProcessLimit
          [Dumplings.Conformance.ChildProcessLimit]::BlockInCurrentProcess()
          $null = & (Join-Path $Toolkit 'Import-Plugins.ps1') -Plugin Installer.Toolkit
          $OriginalFileSystem = (Get-Command Resolve-InstallerFileSystemPath).Module.Path
          $Runspaces = @(Get-Runspace).InstanceId
          $Registry = New-InstallerFamilyRegistry -Plugin (Import-InstallerFamilyPlugin -Path $Manifest)
          $Detection = Invoke-InstallerFamilyOperation -Path $Fixture -Registry $Registry -Operation Detect
          $Inspection = Invoke-InstallerFamilyOperation -Path $Fixture -Registry $Registry -Family $Spec.Aliases[0] -Operation Inspect
          if ($Inspection.Applicability -ne 'match' -or $Inspection.DiagnosticKind) {
            throw "Plugin inspection failed: $($Inspection.Applicability)/$($Inspection.DiagnosticKind) $($Inspection.DiagnosticMessage)"
          }
          $Snapshot.Match = $Detection.Applicability
          $Snapshot.Family = $Detection.Family
          $Snapshot.Mismatch = (Invoke-InstallerFamilyOperation -Path $Negative -Registry $Registry -Operation Detect).Applicability
          $Snapshot.Metadata = $Inspection.Result
          $Files = @((Invoke-InstallerFamilyOperation -Path $Fixture -Registry $Registry -Operation Expand -Options $Options).Result)
          if ((Get-Command Resolve-InstallerFileSystemPath).Module.Path -cne $OriginalFileSystem -or
            (Get-Command -Name $Spec.Probe, $Spec.Inspect, $Spec.Expand, 'New-NativeInstallerFamilyPlugin' -ErrorAction Ignore) -or
            (Get-Module -All -Name PackageModule, InstallerBridge, InstallerParsers)) {
            throw 'The plugin leaked parser commands or loaded an umbrella module.'
          }
          if (Compare-Object $Runspaces @(Get-Runspace).InstanceId) { throw 'The plugin leaked a runspace.' }
        }

        $Provider = ([Management.Automation.PSTypeName]'SharpCompress.Compressors.PPMd.Gentee.GenteePpmdDecoder').Type
        $Snapshot.GenteeProvider = if ($Provider) { $Provider.Assembly.Location }
        $Snapshot.Payloads = @(foreach ($File in $Files) {
            @{
              Path   = [IO.Path]::GetRelativePath($OutputRoot, $File.FullName)
              Length = $File.Length
              Sha256 = (Get-FileHash -LiteralPath $File.FullName -Algorithm SHA256).Hash
            }
          })
        # Payload PE and nested MSI metadata can contain GUID-named parser scratch paths.
        $TempPrefix = (ConvertTo-Json -InputObject ([IO.Path]::GetTempPath()) -Compress).Trim('"')
        $ScratchPattern = [regex]::Escape($TempPrefix) + '[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}'
        $Snapshot.Metadata = ($Snapshot.Metadata | ConvertTo-Json -Depth 90 -Compress -WarningAction Stop) -creplace $ScratchPattern, '<parser scratch>' |
          ConvertFrom-Json -AsHashtable -Depth 90
        ConvertTo-Json -InputObject $Snapshot -Depth 100 -Compress -WarningAction Stop
      } -args $Manifest, $Fixture, $Unrelated, $Selector, $Directory, $Package, $Toolkit, $ProcessLimit, ($Direct ? 'Direct' : 'Staged') 2>&1
      $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
      return , ([Text.Json.Nodes.JsonNode]::Parse(($Output -join "`n")))
    }
  }

  It 'stages <Family> with its exact dependency files and notices but no worker' -ForEach @(
    @{ Family = 'CreateInstall' }
    @{ Family = 'DeployMaster' }
    @{ Family = 'PaquetBuilder' }
    @{ Family = 'InstallAware' }
  ) {
    $Id = "Installer.$Family"
    $Stage = $Stages[$Family]
    $Plugin = Join-Path $Stage "Plugins/$Id"
    & "$PSScriptRoot/Support/Assert-StoreExport.ps1" -CheckoutStore $Package -Stage $Stage -Plugin $Id
    (Import-PowerShellDataFile -LiteralPath "$Plugin/Plugin.psd1").Runtime | Should -BeExactly 'Runtime.ps1'
    $Manifest = Import-PowerShellDataFile -LiteralPath (Join-Path $Plugin "$Id.psd1")
    $Files = @($Manifest.PrivateData.NativeParser.Imports) + @($Manifest.RootModule, '../Installer.Toolkit/Invoke-IndependentInstallerCommand.ps1', 'LICENSE', 'NOTICE')
    foreach ($File in $Files) {
      Test-Path -LiteralPath (Join-Path $Plugin $File) -PathType Leaf | Should -BeTrue -Because $File
    }
    (Get-ChildItem -LiteralPath $Plugin -Recurse -File).Name | Should -Not -Contain 'Cli.ps1'
    (Get-ChildItem -LiteralPath $Plugin -Recurse -File).Name | Should -Not -Contain 'InstallerBridge.psm1'
  }

  It 'matches direct inspection and extraction for <Case>' -ForEach @(
    @{
      Family = 'CreateInstall'; Id = 'create-install'; Case = 'Balabolka'; Selector = 'clipboard.wav'
      Relative      = 'Installers/CreateInstall/CrossPlusA.Balabolka/Current/CrossPlusA.Balabolka.setup.exe'
      Hash          = 'D921077AFBE36A4BA2337D8CA3A982E43752314905C9C3641C1BF68C1977260F'
      PayloadSha256 = 'B2391C7751F6EC3296650D6D15C280DA53B6266E2BF5DEEF15DD729C7DA745ED'
    }
    @{
      Family = 'DeployMaster'; Id = 'deploy-master'; Case = 'DeployMaster 2.5.3'; Selector = 'Payload/identity.c'
      Relative = 'Installers/DeployMaster/JGsoft.DeployMaster/2.5.3/SetupDeployMasterDemo.exe'
      Hash     = '53F52AB3B0B67C45118900C661EEECC7840702A8F96EC243DB18F917B0CAA374'
    }
    @{
      Family = 'DeployMaster'; Id = 'deploy-master'; Case = 'Brinno Video Player'; Selector = 'bvplay.exe'
      Relative = 'Installers/DeployMaster/Brinno.BrinnoVideoPlayer/1.139.00/Setup Brinno Video Player.exe'
      Hash     = 'C0E310E9608D2A99B7819FF611EA584A354478B6D14308A88FE3D58A63552F6B'
    }
    @{
      Family = 'PaquetBuilder'; Id = 'paquet-builder'; Case = 'Paquet Builder 2.6'; Selector = 'PBuilder.exe'
      Relative      = 'Installers/PaquetBuilder/GDGSoftware.PaquetBuilder/20010415133655/pbinst.exe'
      Hash          = 'D39AB2A60D9888A457F44CB63355BD72D9FD66D594462EF51763EE7F662D8923'
      PayloadSha256 = 'DBB2FA1F2B4245E7151E1EEC1A1D9DCF6B94426A495875EE78007116F147A2B3'
    }
    @{
      Family = 'PaquetBuilder'; Id = 'paquet-builder'; Case = 'Paquet Builder 2.7'; Selector = 'PBSetup.msi'
      Relative    = 'Installers/PaquetBuilder/GDGSoftware.PaquetBuilder/20021007004621/pbinst.exe'
      Hash        = '38E85F7E7FB206396B7450486BD48780FA59D09CA9796B075B76C3A6FC0CFF9D'
      ProductCode = '{92624FCF-ECCC-4275-9838-2CF09C9785D9}'
    }
    @{ Family = 'InstallAware'; Id = 'install-aware'; Case = 'synthetic InstallAware project'; Selector = 'Example_Setup.mia' }
  ) {
    $Fixture = if ($Relative) { Resolve-DumplingsTestFixturePath $Relative } else { Join-Path $TestDrive 'installaware-project.exe' }
    if (-not (Test-Path -LiteralPath $Fixture -PathType Leaf)) {
      Set-ItResult -Skipped -Because "Missing offline fixture: $Fixture"
      return
    }
    if ($Hash) { (Get-DumplingsTestFixtureHash -Path $Fixture) | Should -BeExactly $Hash }
    $Plugin = Join-Path $Stages[$Family] "Plugins/Installer.$Family"
    $Parameters = @{ Manifest = Join-Path $Plugin "Installer.$Family.psd1"; Fixture = $Fixture; Selector = $Selector }
    $Direct = Invoke-LegacyFamilyProof @Parameters -Directory (Join-Path $TestDrive "$Case direct") -Direct
    $Staged = Invoke-LegacyFamilyProof @Parameters -Directory (Join-Path $TestDrive "$Case staged")
    $Direct['ProcessId'].ToString() | Should -Not -Be $Staged['ProcessId'].ToString()
    $Direct['Match'].GetValue[bool]() | Should -BeTrue
    $Direct['Mismatch'].GetValue[bool]() | Should -Be ($Family -ceq 'InstallAware')
    $Staged['Match'].ToString() | Should -BeExactly 'match'
    $Staged['Family'].ToString() | Should -BeExactly $Id
    $Staged['Mismatch'].ToString() | Should -BeExactly 'mismatch'
    if ($ProductCode) { $Staged['Metadata']['ProductCode'].ToString() | Should -BeExactly $ProductCode }
    if ($Family -ceq 'CreateInstall') {
      $Staged['GenteeProvider'].ToString() | Should -BeExactly (Join-Path $Plugin 'Assets/Providers/SharpCompress.Gentee/SharpCompress.Gentee.dll')
    }
    $Staged['Payloads'].Count | Should -Be 1
    if ($PayloadSha256) { $Staged['Payloads'][0]['Sha256'].ToString() | Should -BeExactly $PayloadSha256 }
    foreach ($Field in 'Metadata', 'Payloads') {
      [Text.Json.Nodes.JsonNode]::DeepEquals($Staged[$Field], $Direct[$Field]) | Should -BeTrue -Because "$Field must match the direct parser"
    }
  }
}
