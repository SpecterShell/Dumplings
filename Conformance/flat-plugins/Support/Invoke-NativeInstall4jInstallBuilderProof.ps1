#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param (
  [string]$Manifest,
  [string]$PackageRoot,
  [string]$HostStage,
  [string]$Fixture,
  [string]$Mismatch,
  [string]$Selector,
  [string]$WorkDirectory
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Spec = (Import-PowerShellDataFile -LiteralPath $Manifest).PrivateData.NativeParser
$Options = @{ DestinationPath = './payloads'; Name = $Selector; MaximumExpandedBytes = 512MB }
$Result = @{}

Push-Location -LiteralPath $WorkDirectory
try {
  if ($PackageRoot) {
    $Sources = & (Join-Path $PSScriptRoot 'Get-StageCheckoutSources.ps1') -Manifest $Manifest -PackageRoot $PackageRoot
    foreach ($Import in $Spec.Imports) {
      Import-Module $Sources[$Import] -ErrorAction Stop
    }
    $Native = Import-Module $Sources["Libraries/Installers/$($Spec.Module).psm1"] -PassThru -ErrorAction Stop
    $Result.Detect = & $Native.ExportedFunctions[$Spec.Probe] -Path $Fixture
    $Result.Mismatch = & $Native.ExportedFunctions[$Spec.Probe] -Path $Mismatch
    $Result.Inspect = & $Native.ExportedFunctions[$Spec.Inspect] -Path $Fixture
    if ($Spec.Module -eq 'Install4jPlugin') {
      # The wrong PE contains the legacy scan markers, but no validated install4j container.
      $Legacy = Import-Module $Sources['Libraries/Installers/Install4j.psm1'] -PassThru -ErrorAction Stop
      $Result.LegacyMarkerMatch = & $Legacy.ExportedFunctions['Test-Install4jInstaller'] -Path $Mismatch
    }
    $Expanded = @(& $Native.ExportedFunctions[$Spec.Expand] -Path $Fixture @Options -CollisionAction Rename)
  } else {
    Add-Type -LiteralPath (Join-Path $PSScriptRoot 'ChildProcessLimit.cs')
    [Dumplings.Conformance.ChildProcessLimit]::BlockInCurrentProcess()
    $null = & (Join-Path $HostStage 'Import-Plugins.ps1') -Plugin Installer.Toolkit
    $OriginalFileSystem = (Get-Command Resolve-InstallerFileSystemPath).Module.Path
    $Runspaces = @(Get-Runspace).InstanceId
    $Registry = New-InstallerFamilyRegistry -Plugin (Import-InstallerFamilyPlugin -Path $Manifest)
    $Request = @{ Registry = $Registry; Family = $Spec.Aliases[0]; Path = $Fixture }
    $Detection = Invoke-InstallerFamilyOperation @Request -Operation Detect
    $Inspection = Invoke-InstallerFamilyOperation @Request -Operation Inspect
    if ($Inspection.Applicability -ne 'match' -or $Inspection.DiagnosticKind) {
      throw "Plugin inspection failed: $($Inspection.Applicability)/$($Inspection.DiagnosticKind) $($Inspection.DiagnosticMessage)"
    }
    $Result.Detect = $Detection.Applicability
    $Result.Family = $Detection.Family
    $Result.Role = $Detection.Evidence[0].Role
    $Result.Mismatch = (Invoke-InstallerFamilyOperation -Registry $Registry -Path $Mismatch -Operation Inspect).Applicability
    $Result.Inspect = $Inspection.Result
    $Expanded = @((Invoke-InstallerFamilyOperation @Request -Operation Expand -Options $Options).Result)
    if ((Get-Command Resolve-InstallerFileSystemPath).Module.Path -cne $OriginalFileSystem -or
      (Get-Command -Name $Spec.Probe, $Spec.Inspect, $Spec.Expand, 'New-NativeInstallerFamilyPlugin', 'Invoke-IndependentInstallerCommand' -ErrorAction Ignore) -or
      (Get-Module -All -Name PackageModule, InstallerBridge, InstallerParsers, Install4j, Install4jPlugin, InstallBuilder)) {
      throw 'The plugin leaked parser commands or changed the host filesystem module.'
    }
    if (Compare-Object $Runspaces @(Get-Runspace).InstanceId) { throw 'The plugin leaked a runspace.' }
  }
} finally { Pop-Location }

$Result.Process = $PID
$Result.ArchiveAssembly = if ('SharpCompress.Archives.ArchiveFactory' -as [type]) {
  [SharpCompress.Archives.ArchiveFactory].Assembly.Location
}
$Destination = Join-Path $WorkDirectory 'payloads'
$Result.ExpansionReturn = @(foreach ($Item in $Expanded) {
    $Path = if ($Item -is [IO.FileInfo]) { $Item.FullName } else { [string]$Item }
    @{ Type = $Item.GetType().Name; Path = [IO.Path]::GetRelativePath($Destination, $Path) }
  })
$Result.Payloads = @(Get-ChildItem -LiteralPath $Destination -Recurse -File | Sort-Object FullName | ForEach-Object {
    @{
      Path   = [IO.Path]::GetRelativePath($Destination, $_.FullName)
      Length = $_.Length
      Sha256 = (Get-FileHash -LiteralPath $_.FullName).Hash
    }
  })

function ConvertTo-JsonLauncherParameterMap ([Collections.IDictionary]$Parameters) {
  $Object = @{}
  foreach ($Pair in $Parameters.GetEnumerator()) { $Object[[string]$Pair.Key] = $Pair.Value }
  $Object
}

# The native launcher parameter IDs are integers; JSON object keys must be strings.
if ($Spec.Module -eq 'Install4jPlugin' -and $Result.Inspect.LauncherConfiguration) {
  $Launcher = $Result.Inspect.LauncherConfiguration
  $Launcher.AnsiParameters = ConvertTo-JsonLauncherParameterMap $Launcher.AnsiParameters
  $Launcher.LocalizedParameters = ConvertTo-JsonLauncherParameterMap $Launcher.LocalizedParameters
  $Nested = @{}
  foreach ($Record in $Launcher.NestedParameters.GetEnumerator()) {
    $Nested[$Record.Key] = ConvertTo-JsonLauncherParameterMap $Record.Value
  }
  $Launcher.NestedParameters = $Nested
}
ConvertTo-Json -InputObject $Result -Depth 90 -Compress -WarningAction Stop
