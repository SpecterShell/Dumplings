#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param (
  [string]$Manifest,
  [string]$Fixture,
  [string]$Unrelated,
  [string]$Selector,
  [string]$Evidence,
  [string]$WorkDirectory,
  [string]$SourceRoot,
  [string]$Toolkit
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
Set-Location -LiteralPath $WorkDirectory
$env:TMP = $env:TEMP = (New-Item -Path (Join-Path $WorkDirectory 'scratch') -ItemType Directory).FullName
$Spec = Import-PowerShellDataFile -LiteralPath $Manifest
$IsFamily = [bool]$Spec.PrivateData.DumplingsInstallerPlugin
$Parser = if ($IsFamily) { $Spec.PrivateData.NativeParser } else {
  @{ Module = 'Tauri'; Probe = 'Test-TauriExecutable'; Inspect = 'Get-TauriExecutableInfo'; Expand = 'Expand-TauriExecutable'; Imports = @($Spec.RequiredModules; $Spec.NestedModules) }
}
$Options = @{ DestinationPath = './payloads'; Name = $Selector; MaximumExpandedBytes = 256MB }

if (-not $SourceRoot) {
  Add-Type -LiteralPath (Join-Path $PSScriptRoot 'ChildProcessLimit.cs')
  [Dumplings.Conformance.ChildProcessLimit]::BlockInCurrentProcess()
}

$Id = $Role = $null
if ($IsFamily -and -not $SourceRoot) {
  $null = & (Join-Path $Toolkit 'Import-Plugins.ps1') -Plugin Installer.Toolkit
  $FileSystem = (Get-Command Resolve-InstallerFileSystemPath).Module.Path
  $Runspaces = @(Get-Runspace).InstanceId
  $Registry = New-InstallerFamilyRegistry -Plugin (Import-InstallerFamilyPlugin -Path $Manifest)
  $Request = @{ Registry = $Registry; Family = $Parser.Aliases[0]; Path = $Fixture }
  $Detection = Invoke-InstallerFamilyOperation @Request -Operation Detect
  $Id = $Detection.Family
  $Role = $Detection.Evidence[0].Role
  $Matched = $Detection.Applicability -eq 'match'
  $Mismatch = (Invoke-InstallerFamilyOperation -Registry $Registry -Path $Unrelated -Operation Detect).Applicability -eq 'mismatch'
  $Inspection = Invoke-InstallerFamilyOperation @Request -Operation Inspect
  if ($Inspection.Applicability -ne 'match' -or $Inspection.DiagnosticKind) {
    throw "Plugin inspection failed: $($Inspection.Applicability)/$($Inspection.DiagnosticKind) $($Inspection.DiagnosticMessage)"
  }
  $Info = $Inspection.Result
  $null = Invoke-InstallerFamilyOperation @Request -Operation Expand -Options $Options
  if ((Get-Command Resolve-InstallerFileSystemPath).Module.Path -cne $FileSystem -or
    (Get-Command -Name $Parser.Probe, $Parser.Inspect, $Parser.Expand, 'New-NativeInstallerFamilyPlugin' -ErrorAction Ignore) -or
    (Get-Module -All -Name PackageModule, InstallerParsers, InstallerBridge, $Parser.Module)) {
    throw 'The native family changed the toolkit command table.'
  }
  if (Compare-Object $Runspaces @(Get-Runspace).InstanceId) { throw 'The native family leaked a runspace.' }
} elseif (-not $SourceRoot) {
  $InvokeTauriStage = {
    param($Stage, $Settings)
    $ErrorActionPreference = 'Stop'
    $Families = @(& (Join-Path $Stage 'Import-Plugins.ps1') -Plugin Provider.Tauri -Runtime)
    if ($Families.Count) { throw 'Tauri initialization returned an installer family.' }
    Import-Module (Join-Path $Stage 'PluginLayout.psm1')
    $Provider = New-DumplingsPluginServiceDefinition -Path $Stage -Plugin 'Provider.Tauri'
    $Consumer = @{
      Id = 'TauriProof'; Requires = @{ 'Provider.Tauri' = 'Provider.Tauri' }; Provides = @('proof.tauri'); Config = $Settings
      Apply = {
        param($Context, $Config)
        $Commands = $Context.Services['Provider.Tauri']
        $Test = $Commands['Test-TauriExecutable']
        $Inspect = $Commands['Get-TauriExecutableInfo']
        $Expand = $Commands['Expand-TauriExecutable']
        $Options = $Config.Options
        $Positive = & $Test -Path $Config.Fixture
        $Negative = -not (& $Test -Path $Config.Unrelated)
        $Inspection = & $Inspect -Path $Config.Fixture
        $null = & $Expand -Path $Config.Fixture @Options -CollisionAction Rename
        $Context.Provide('proof.tauri', @{ Matched = $Positive; Mismatch = $Negative; Info = $Inspection })
      }
    }
    $Runtime = Start-DumplingsPluginRuntime -Plugin $Consumer, $Provider
    try {
      $Runtime.Registry.Resolve('proof.tauri', 'TauriProof')
    } finally { $Runtime.Dispose() }
  }

  $Stage = (Resolve-Path -LiteralPath (Join-Path (Split-Path -Parent $Manifest) '../..')).Path
  $Options.DestinationPath = Join-Path $WorkDirectory 'payloads'
  $ProviderRunspace = [runspacefactory]::CreateRunspace()
  $Shell = [powershell]::Create()
  try {
    $ProviderRunspace.Open()
    $Shell.Runspace = $ProviderRunspace
    $null = $Shell.AddScript($InvokeTauriStage.ToString()).AddArgument($Stage).AddArgument(@{
        Fixture = $Fixture; Unrelated = $Unrelated; Options = $Options
      })
    $Output = $Shell.Invoke()
    if ($Shell.Streams.Error.Count) { throw $Shell.Streams.Error[0] }
    $Matched = $Output[0].Matched
    $Mismatch = $Output[0].Mismatch
    $Info = $Output[0].Info
  } finally {
    $Shell.Dispose()
    $ProviderRunspace.Dispose()
  }

  if (Get-Command -Name $Parser.Probe, $Parser.Inspect, $Parser.Expand, 'Get-PELayout', 'Import-InstallerManagedSource' -ErrorAction Ignore) {
    throw 'The Tauri provider changed the caller command table.'
  }
} else {
  if ($IsFamily) {
    $Sources = & (Join-Path $PSScriptRoot 'Get-StageCheckoutSources.ps1') -Manifest $Manifest -PackageRoot $SourceRoot
    foreach ($Import in $Parser.Imports) { Import-Module $Sources[$Import] -DisableNameChecking }
    $Native = Import-Module $Sources["Libraries/Installers/$($Parser.Module).psm1"] -PassThru
  } else {
    . (Join-Path $SourceRoot '../../Utilities/Testing/Import-DumplingsTestPlugins.ps1') -Plugin Provider.Tauri -StorePath $SourceRoot
    $Native = Get-Module Tauri
  }
  $Matched = & $Native.ExportedFunctions[$Parser.Probe] -Path $Fixture
  $Mismatch = -not (& $Native.ExportedFunctions[$Parser.Probe] -Path $Unrelated)
  $Info = & $Native.ExportedFunctions[$Parser.Inspect] -Path $Fixture
  $null = & $Native.ExportedFunctions[$Parser.Expand] -Path $Fixture @Options -CollisionAction Rename
}

$StructuralEvidence = $Info
foreach ($Property in ($Evidence -split '\.')) { $StructuralEvidence = $StructuralEvidence.$Property }
$Destination = Join-Path $WorkDirectory 'payloads'
$Result = @{
  Matched = $Matched; Mismatch = $Mismatch; Family = $Id; Role = $Role; Process = $PID
  Evidence             = $StructuralEvidence
  Metadata             = $Info | Select-Object -Property Family, InstallerType, DisplayName, DisplayVersion, Publisher, ProductCode, Scope, Framework, FileKind, Architecture, AssetCount
  DiagnosticIds        = @($Info.Diagnostics.Id | Sort-Object -Unique)
  Payloads             = @(Get-ChildItem -LiteralPath $Destination -File -Recurse | Sort-Object FullName | ForEach-Object {
      @{ Path = [IO.Path]::GetRelativePath($Destination, $_.FullName); Length = $_.Length; Hash = (Get-FileHash -LiteralPath $_.FullName).Hash }
    })
  ManagedCabinetLoaded = $null -ne ('Dumplings.InstallerInfrastructure.ManagedCabinet' -as [type])
  CabinetAssembly      = if ('Microsoft.Deployment.Compression.Cab.CabInfo' -as [type]) { [Microsoft.Deployment.Compression.Cab.CabInfo].Assembly.Location }
  MsiAssembly          = if ('Microsoft.Deployment.WindowsInstaller.Database' -as [type]) { [Microsoft.Deployment.WindowsInstaller.Database].Assembly.Location }
}
ConvertTo-Json -InputObject $Result -Depth 12 -Compress -WarningAction Stop
