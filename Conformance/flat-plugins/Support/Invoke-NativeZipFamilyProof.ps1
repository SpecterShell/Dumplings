#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param(
  [Parameter(Mandatory)][string]$Manifest,
  [Parameter(Mandatory)][string]$Fixture,
  [Parameter(Mandatory)][string]$UnrelatedOverlay,
  [Parameter(Mandatory)][string]$OtherFamilyFixture,
  [Parameter(Mandatory)][string]$Selector,
  [Parameter(Mandatory)][string]$WorkDirectory,
  [string]$SourceRoot,
  [string]$ToolkitStage
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
Set-Location -LiteralPath $WorkDirectory
$env:TMP = $env:TEMP = (New-Item -Path (Join-Path $WorkDirectory 'scratch') -ItemType Directory).FullName
$Spec = (Import-PowerShellDataFile -LiteralPath $Manifest).PrivateData
$Parser = $Spec.NativeParser
$Options = @{ DestinationPath = './payloads'; Name = $Selector; MaximumExpandedBytes = 64MB }
$Result = [ordered]@{}

if ($SourceRoot) {
  $Sources = & (Join-Path $PSScriptRoot 'Get-StageCheckoutSources.ps1') -Manifest $Manifest -PackageRoot $SourceRoot
  foreach ($Relative in $Parser.Imports) {
    Import-Module -Name $Sources[$Relative] -DisableNameChecking
  }
  Import-Module -Name $Sources["Libraries/Installers/$($Parser.Module).psm1"] -DisableNameChecking
  $Result.ValidProbe = & $Parser.Probe -Path $Fixture
  $Result.UnrelatedProbe = & $Parser.Probe -Path $UnrelatedOverlay
  $Result.OtherFamilyProbe = & $Parser.Probe -Path $OtherFamilyFixture
  $Result.HasZipOverlay = [bool](Get-EmbeddedZipArchiveRange -Path $UnrelatedOverlay)
  $Result.Metadata = & $Parser.Inspect -Path $Fixture
  $Files = @(& $Parser.Expand -Path $Fixture @Options -CollisionAction Rename)
} else {
  Add-Type -Path (Join-Path $PSScriptRoot 'ChildProcessLimit.cs')
  [Dumplings.Conformance.ChildProcessLimit]::BlockInCurrentProcess()
  $null = & (Join-Path $ToolkitStage 'Import-Plugins.ps1') -Plugin Installer.Toolkit
  $FileSystem = (Get-Command Resolve-InstallerFileSystemPath).Module.Path
  $Runspaces = @(Get-Runspace).InstanceId
  $Family = Import-InstallerFamilyPlugin -Path $Manifest
  $Registry = New-InstallerFamilyRegistry -Plugin $Family
  $Result.Named = Invoke-InstallerFamilyOperation -Path $Fixture -Registry $Registry -Family $Parser.Aliases[0] -Operation Detect
  $Result.Auto = Invoke-InstallerFamilyOperation -Path $Fixture -Registry $Registry -Operation Detect
  $Result.Unrelated = Invoke-InstallerFamilyOperation -Path $UnrelatedOverlay -Registry $Registry -Operation Detect
  $Result.OtherFamily = Invoke-InstallerFamilyOperation -Path $OtherFamilyFixture -Registry $Registry -Operation Detect
  $Inspection = Invoke-InstallerFamilyOperation -Path $Fixture -Registry $Registry -Operation Inspect
  if ($Inspection.DiagnosticKind) { throw "Unexpected inspection diagnostic: $($Inspection.DiagnosticKind): $($Inspection.DiagnosticMessage)" }
  $Result.Metadata = $Inspection.Result
  $Files = @((Invoke-InstallerFamilyOperation -Path $Fixture -Registry $Registry -Operation Expand -Options $Options).Result)
  if ((Get-Command Resolve-InstallerFileSystemPath).Module.Path -cne $FileSystem -or
    (Get-Command -Name $Parser.Probe, $Parser.Inspect, $Parser.Expand -ErrorAction SilentlyContinue)) {
    throw 'The plugin changed the toolkit command table.'
  }
  if (Compare-Object $Runspaces @(Get-Runspace).InstanceId) { throw 'The plugin leaked a runspace.' }
}

$Result.ArchiveAssembly = [SharpCompress.Archives.ArchiveFactory].Assembly.Location
$Result.ManagedCabinetLoaded = $null -ne ([System.Management.Automation.PSTypeName]'Dumplings.InstallerInfrastructure.ManagedCabinet').Type
$CabinetType = ([System.Management.Automation.PSTypeName]'Microsoft.Deployment.Compression.Cab.CabInfo').Type
$Result.CabinetAssembly = if ($CabinetType) { $CabinetType.Assembly.Location }
$Result.ExistingOutput = Get-Content -LiteralPath (Join-Path './payloads' $Selector) -Raw
$Result.Payloads = @(foreach ($File in $Files) {
    [ordered]@{
      Path   = [IO.Path]::GetRelativePath($WorkDirectory, $File.FullName)
      Length = $File.Length
      Sha256 = (Get-FileHash -LiteralPath $File.FullName -Algorithm SHA256).Hash
    }
  })

# Keep the integer exit codes in the snapshot rather than coercing dictionary keys to strings.
$ExitCodes = $Result.Metadata.PSObject.Properties['ExitCodeEvidence']
if ($ExitCodes) { $ExitCodes.Value = @($ExitCodes.Value.GetEnumerator() | Select-Object Key, Value) }

# Actual Installer reports PE evidence from payloads extracted under GUID-named scratch directories.
$ScratchPrefix = (ConvertTo-Json -InputObject ([IO.Path]::GetTempPath()) -Compress).Trim('"')
$ScratchPattern = [regex]::Escape($ScratchPrefix) + '[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}'
($Result | ConvertTo-Json -Depth 100 -Compress) -creplace $ScratchPattern, '<parser scratch>'
