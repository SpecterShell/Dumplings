#Requires -Version 7.4
# SPDX-License-Identifier: MIT

Describe 'Relocated Installer.MSI and Installer.Toolkit' -Skip:(-not $IsWindows) {
  BeforeAll {
    $Root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
    $SourceModule = Join-Path $Root 'Modules/Dumplings.Plugins'
    . (Join-Path $SourceModule 'Tests/Support/TestFixture.ps1')
    $Stage = Join-Path $TestDrive 'relocated installation'
    $Built = & (Join-Path $Root 'Utilities/Testing/New-DumplingsPluginStage.ps1') -Destination (Join-Path $TestDrive 'assembled') -Plugin Installer.MSI
    Move-Item -LiteralPath $Built.FullName -Destination $Stage

    function Invoke-MsiStageTestChild ([scriptblock]$Check, [string[]]$ArgumentList) {
      Push-Location -LiteralPath $TestDrive
      try {
        $Output = & (Join-Path $PSHOME 'pwsh.exe') -NoProfile -NonInteractive -Command $Check -args $ArgumentList
        $LASTEXITCODE | Should -Be 0
        $Output
      } finally {
        Pop-Location
      }
    }
  }

  It 'reads requested table rows from the relocated standalone module without loading DTF' {
    $Fixture = Resolve-DumplingsTestFixturePath (Resolve-DumplingsTestFixtureCatalogPath 'ScreenToGif-2.43.2-x64.msi')
    if (!(Test-Path -LiteralPath $Fixture)) { Set-ItResult -Skipped -Because 'Offline ScreenToGif fixture is unavailable.'; return }
    $Result = Invoke-MsiStageTestChild -ArgumentList @($Stage, $Fixture) -Check {
      param($Root, $Path)
      $ErrorActionPreference = 'Stop'
      Import-Module (Join-Path $Root 'Plugins/Installer.MSI/Libraries/Installers/MSIPartial.psm1')
      $Stream = [IO.File]::OpenRead($Path)
      try { $Data = Get-MsiTableData $Stream -Table Property, Directory, Component } finally { $Stream.Dispose() }
      if ($Data.Status -cne 'Complete') { throw $Data.Diagnostic }
      if ('Microsoft.Deployment.WindowsInstaller.Database' -as [type]) { throw 'Row inspection loaded DTF.' }
      [ordered]@{ Names = @($Data.Tables.Name); Rows = @($Data.Tables | ForEach-Object { $_.Rows.Count }) } | ConvertTo-Json -Compress
    }
    $Data = $Result | ConvertFrom-Json
    $Data.Names | Should -BeExactly @('Property', 'Directory', 'Component')
    @($Data.Rows | Where-Object { $_ -le 0 }).Count | Should -Be 0
  }

  It 'builds a detached classifier snapshot without loading DTF in a relocated process' {
    $Fixture = Resolve-DumplingsTestFixturePath (Resolve-DumplingsTestFixtureCatalogPath 'ScreenToGif-2.43.2-x64.msi')
    if (!(Test-Path -LiteralPath $Fixture)) { Set-ItResult -Skipped -Because 'Offline ScreenToGif fixture is unavailable.'; return }
    $Json = Invoke-MsiStageTestChild -ArgumentList @($Stage, $Fixture) -Check {
      param($Root, $Path)
      $ErrorActionPreference = 'Stop'
      Import-Module (Join-Path $Root 'Plugins/Installer.MSI/Libraries/Installers/MSIPartial.psm1')
      $Stream = [IO.File]::OpenRead($Path)
      try { $Data = Get-MsiStaticSnapshot $Stream } finally { $Stream.Dispose() }
      if ($Data.Status -cne 'Complete') { throw $Data.Diagnostic }
      if ('Microsoft.Deployment.WindowsInstaller.Database' -as [type]) { throw 'Snapshot inspection loaded DTF.' }
      [ordered]@{
        ProductName = $Data.Snapshot.Properties['ProductName']; Template = $Data.Snapshot.SummaryInfo.Template
        ComponentCount = $Data.Snapshot.ComponentRows.Count; WordCount = $Data.Snapshot.SummaryInfo.WordCount
      } | ConvertTo-Json -Compress
    }
    $Data = $Json | ConvertFrom-Json
    $Data.ProductName | Should -BeExactly 'ScreenToGif'
    $Data.Template | Should -BeExactly 'x64;1033'
    $Data.ComponentCount | Should -BeGreaterThan 0
    $Data.WordCount | Should -Be 2
  }

  It 'exports the MSI host and its dependency closure without selecting an MSI variant' {
    & "$PSScriptRoot/Support/Assert-StoreExport.ps1" -CheckoutStore $SourceModule -Stage $Stage -Plugin Installer.MSI
    (Import-PowerShellDataFile -LiteralPath "$Stage/Plugins/Installer.MSI/Plugin.psd1").Runtime | Should -BeNullOrEmpty
    Test-Path -LiteralPath "$Stage/Plugins/Installer.MSI.InProcess" | Should -BeFalse
  }

  It 'runs full managed script inspection from the parent stage without DTF' {
    $Fixture = Resolve-DumplingsTestFixturePath (Resolve-DumplingsTestFixtureCatalogPath 'Housatonic.ProjectViewer365.x64.msi')
    if (!(Test-Path -LiteralPath $Fixture)) { Set-ItResult -Skipped -Because 'Offline Housatonic fixture is unavailable.'; return }
    $Output = Invoke-MsiStageTestChild -Check {
      param($Stage, $Fixture)
      $ErrorActionPreference = 'Stop'
      Import-Module "$Stage/Plugins/Installer.MSI/Libraries/Installers/MSIManaged.psm1"
      $Info = Get-MsiManagedInstallerInfo $Fixture
      if ('Microsoft.Deployment.WindowsInstaller.Database' -as [type]) { throw 'Managed stage loaded DTF.' }
      if (!$Info.InstallShieldScriptInfo.Analysis -or 'CheckKey' -notin $Info.InstallShieldScriptInfo.EntryPoints) { throw 'Managed script enrichment was incomplete.' }
      'ok'
    } -ArgumentList $Stage, $Fixture
    $Output | Should -BeExactly 'ok'
  }

  It 'loads Toolkit on its own without registering a family or loading an MSI backend' {
    $Output = Invoke-MsiStageTestChild -Check {
      param($Stage)
      $ErrorActionPreference = 'Stop'
      if (@(& "$Stage/Import-Plugins.ps1" -Plugin Installer.Toolkit).Count -ne 0) { throw 'Toolkit returned a family.' }
      $null = Get-Command New-InstallerFamilyRegistry, Invoke-InstallerFamilyOperation, Resolve-InstallerFileSystemPath -ErrorAction Stop
      if (Get-Command Get-AdvancedInstallerMsiService -ListImported -ErrorAction Ignore) { throw 'Toolkit exported an MSI service.' }
      if (Get-Module -All -Name MSI, PackageModule, InstallerParsers) { throw 'Toolkit loaded a family or umbrella.' }
      if (([Management.Automation.PSTypeName]'Microsoft.Deployment.WindowsInstaller.Database').Type) { throw 'Toolkit loaded DTF.' }
      'ok'
    } -ArgumentList $Stage
    $Output | Should -BeExactly 'ok'
  }

  It 'reads the staged catalog without loading the native MSI host' {
    $Fixture = Resolve-DumplingsTestFixturePath (Resolve-DumplingsTestFixtureCatalogPath 'ScreenToGif-2.43.2-x64.msi')
    if (!(Test-Path -LiteralPath $Fixture -PathType Leaf)) { Set-ItResult -Skipped -Because "Missing offline fixture: $Fixture"; return }
    (Get-DumplingsTestFixtureHash -Path $Fixture) | Should -BeExactly '37AA0A58DAEAFBB068ED5039D93892399A25568610B63B7D1E6C3F007D10B8CC'
    $Output = Invoke-MsiStageTestChild -Check {
      param($Stage, $Fixture)
      $ErrorActionPreference = 'Stop'
      Import-Module "$Stage/Plugins/Installer.MSI/Libraries/Installers/MSIPartial.psm1" -ErrorAction Stop
      $Stream = [IO.File]::OpenRead($Fixture)
      try { $Catalog = Get-MsiTableCatalog -Stream $Stream } finally { $Stream.Dispose() }
      if ($Catalog.Status -ne 'Complete') { throw $Catalog.Diagnostic }
      if ('Microsoft.Deployment.WindowsInstaller.Database' -as [type]) { throw 'The managed catalog loaded DTF.' }
      @{
        Tables  = $Catalog.Tables.Count
        Columns = ($Catalog.Tables.Columns | Measure-Object).Count
        Binary  = ($Catalog.Tables | Where-Object Name -CEQ 'Binary').Columns[1].StorageType
      } | ConvertTo-Json -Compress
    } -ArgumentList $Stage, $Fixture
    $Result = $Output | ConvertFrom-Json
    $Result.Tables | Should -Be 30
    $Result.Columns | Should -Be 145
    $Result.Binary | Should -BeExactly 'Binary'
  }

  It 'keeps the Advanced Installer service out of the MSI host' {
    $Output = Invoke-MsiStageTestChild -Check {
      param($Stage)
      $ErrorActionPreference = 'Stop'
      $null = & "$Stage/Import-Plugins.ps1" -Plugin Installer.MSI
      if (Get-Command Get-AdvancedInstallerMsiService -ListImported -ErrorAction Ignore) {
        throw 'The MSI host imported a service owned by Advanced Installer.'
      }
      if (Get-Command Get-AdvancedInstallerMsiInfo, Get-AdvancedInstallerFormatInfo, Expand-AdvancedInstaller, Invoke-InstallerBridgeCommand -ListImported -ErrorAction Ignore) {
        throw 'The MSI service exposed private parser or bridge commands.'
      }
      if (Get-Module -All -Name InstallerBridge, InstallerParsers) { throw 'The MSI service loaded a worker bridge.' }
      'ok'
    } -ArgumentList $Stage
    $Output | Should -BeExactly 'ok'
  }

  It 'probes native database structure and only dispatches supported MSI operations' {
    $Output = Invoke-MsiStageTestChild -Check {
      param($Stage, $Scratch)
      $ErrorActionPreference = 'Stop'
      Set-Location -LiteralPath $Scratch
      $Plugins = @(& "$Stage/Import-Plugins.ps1")
      if ($Plugins.Count) { throw 'Importing the MSI host registered an installer family.' }
      $Plugins = @(& "$Stage/Plugins/Installer.MSI/Libraries/Installers/MsiHostFamily.ps1")
      if ($Plugins.Count -ne 1 -or $Plugins[0].Id -cne 'msi') { throw 'Expected only the MSI descriptor.' }
      $Registry = New-InstallerFamilyRegistry -Plugin $Plugins

      $Installer = Join-Path $Scratch 'package [renamed].bin'
      $ProductCode = '{45F57222-6C55-4431-A70E-66B12E995AF5}'
      $Database = [Microsoft.Deployment.WindowsInstaller.Database]::new($Installer, [Microsoft.Deployment.WindowsInstaller.DatabaseOpenMode]::Create)
      try {
        $Database.Execute('CREATE TABLE `Property` (`Property` CHAR(72) NOT NULL, `Value` CHAR(0) NOT NULL PRIMARY KEY `Property`)')
        foreach ($Pair in @{ ProductCode = $ProductCode; ProductName = 'Relocated MSI'; ProductVersion = '1.2.3'; Manufacturer = 'Dumplings'; ProductLanguage = '1033' }.GetEnumerator()) {
          $Database.Execute(('INSERT INTO `Property` (`Property`, `Value`) VALUES (''{0}'', ''{1}'')' -f $Pair.Key, $Pair.Value))
        }
        $Database.Commit()
      } finally {
        $Database.Close()
      }

      Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class FlatMsiTestStorage
{
    [DllImport("ole32.dll", CharSet = CharSet.Unicode)]
    private static extern int StgCreateDocfile(string path, uint mode, uint reserved, out IntPtr storage);

    [DllImport("ole32.dll")]
    private static extern int WriteClassStg(IntPtr storage, ref Guid classId);

    public static void Create(string path, Guid classId)
    {
        const uint CreateReadWriteExclusive = 0x1012;
        Marshal.ThrowExceptionForHR(StgCreateDocfile(path, CreateReadWriteExclusive, 0, out IntPtr storage));
        try { Marshal.ThrowExceptionForHR(WriteClassStg(storage, ref classId)); }
        finally { Marshal.Release(storage); }
    }
}
'@
      [FlatMsiTestStorage]::Create((Join-Path $Scratch 'unrelated.msi'), [guid]::Empty)
      [FlatMsiTestStorage]::Create((Join-Path $Scratch 'msi-class-id-only.msi'), '000C1084-0000-0000-C000-000000000046')
      [IO.File]::WriteAllBytes((Join-Path $Scratch 'truncated.msi'), [Convert]::FromHexString('D0CF11E0A1B11AE1'))
      foreach ($Name in 'unrelated.msi', 'msi-class-id-only.msi', 'truncated.msi') {
        $Detection = Invoke-InstallerFamilyOperation -Path $Name -Registry $Registry -Operation Detect
        if ($Detection.Applicability -cne 'mismatch' -or $Detection.Candidates.Count -ne 0) { throw "Incorrect MSI detection for $Name." }
      }

      $Detection = Invoke-InstallerFamilyOperation -Path $Installer -Registry $Registry -Operation Detect
      if ($Detection.Family -cne 'msi' -or $Detection.Applicability -cne 'match' -or $Detection.Result.ProductCode -cne $ProductCode) {
        throw 'Automatic detection did not identify the renamed MSI.'
      }
      $Inspection = Invoke-InstallerFamilyOperation -Path $Installer -Registry $Registry -Family wix -Operation Inspect
      if ($Inspection.DiagnosticKind -or $Inspection.Result.DisplayName -cne 'Relocated MSI' -or $Inspection.Result.Path -cne $Installer) {
        throw "Named MSI inspection failed: $($Inspection.DiagnosticMessage)"
      }
      $Unsupported = Invoke-InstallerFamilyOperation -Path $Installer -Registry $Registry -Operation Expand
      if ($Unsupported.DiagnosticKind -cne 'Unsupported' -or $Unsupported.Family -cne 'msi') { throw 'MSI advertised an unsupported operation.' }
      if (Test-Path -LiteralPath 'ReadOnly') { throw 'The MSI probe created a database copy.' }
      if (Get-Module -All -Name PackageModule, InstallerParsers) { throw 'MSI loaded an umbrella.' }
      $AssemblyPath = [Microsoft.Deployment.WindowsInstaller.Database].Assembly.Location
      if (![IO.Path]::GetRelativePath($Stage, $AssemblyPath).StartsWith('Plugins\Installer.MSI\')) { throw "DTF was loaded from outside the stage: $AssemblyPath" }
      'ok'
    } -ArgumentList $Stage, $TestDrive
    $Output | Should -BeExactly 'ok'
  }

  It 'preserves the native inspection result for <Fixture>' -ForEach @(
    @{ Fixture = 'draw.io-30.2.6.msi' }
    @{ Fixture = 'Tower-13.1.576.msi' }
    @{ Fixture = 'GoogleChromeStandaloneEnterprise-current-x64.msi' }
  ) {
    $Path = Resolve-DumplingsTestFixturePath (Resolve-DumplingsTestFixtureCatalogPath -Name $Fixture)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
      Set-ItResult -Skipped -Because "Missing offline fixture: $Path"
      return
    }
    $Legacy = Invoke-MsiStageTestChild -Check {
      param($SourceModule, $Path)
      $ErrorActionPreference = 'Stop'
      . (Join-Path $SourceModule '../../Utilities/Testing/Import-DumplingsTestPlugins.ps1') -Plugin Installer.MSI -StorePath $SourceModule
      Get-MsiInstallerInfo -Path $Path | ConvertTo-Json -Depth 30 -Compress
    } -ArgumentList $SourceModule, $Path
    $Relocated = Invoke-MsiStageTestChild -Check {
      param($Stage, $Path)
      $ErrorActionPreference = 'Stop'
      $null = & "$Stage/Import-Plugins.ps1"
      $Registry = New-InstallerFamilyRegistry -Plugin @(& "$Stage/Plugins/Installer.MSI/Libraries/Installers/MsiHostFamily.ps1")
      $Reply = Invoke-InstallerFamilyOperation -Path $Path -Registry $Registry
      if ($Reply.Family -cne 'msi' -or $Reply.DiagnosticKind -or !$Reply.Result) {
        throw "Relocated MSI inspection failed: $($Reply.DiagnosticMessage)"
      }
      $Reply.Result | ConvertTo-Json -Depth 30 -Compress
    } -ArgumentList $Stage, $Path
    $Relocated | Should -BeExactly $Legacy
  }
}
