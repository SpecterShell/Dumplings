#Requires -Version 7.4

[CmdletBinding(DefaultParameterSetName = 'Registry')]
param(
  [Parameter(Mandatory)][string]$Manifest,
  [Parameter(Mandatory)][string]$WorkDirectory,
  [Parameter(Mandatory)][string]$Fixture,
  [Parameter(Mandatory)][string]$Selector,
  [Parameter(Mandatory)][string]$FamilyAlias,
  [Parameter(Mandatory)][string]$Unrelated,
  [Parameter(Mandatory)][string]$BareArchive,
  [Parameter(Mandatory)][string]$Decoy,
  [Parameter(Mandatory, ParameterSetName = 'Direct')][string]$SourceRoot,
  [Parameter(Mandatory, ParameterSetName = 'Registry')][string]$HostStage
)

$ErrorActionPreference = 'Stop'
$Plugin = (Import-PowerShellDataFile -LiteralPath $Manifest).PrivateData
$Parser = $Plugin.NativeParser
$env:TEMP = $env:TMP = $WorkDirectory
$Destination = Join-Path $WorkDirectory 'extracted files'
$Options = @{ DestinationPath = $Destination; Name = $Selector; MaximumExpandedBytes = 64MB }

if ($SourceRoot) {
  $Sources = & (Join-Path $PSScriptRoot 'Get-StageCheckoutSources.ps1') -Manifest $Manifest -PackageRoot $SourceRoot
  foreach ($Preload in $Parser.Imports) {
    Import-Module $Sources[$Preload] -DisableNameChecking -ErrorAction Stop
  }
  Import-Module $Sources["Libraries/Installers/$($Parser.Module).psm1"] -ErrorAction Stop
  $Detect = "$($Parser.Module)\$($Parser.Probe)"
  $Inspection = & "$($Parser.Module)\$($Parser.Inspect)" -Path $Fixture
  $Detection = if (& $Detect -Path $Fixture) { 'match' } else { 'mismatch' }
  $ArchiveLength = (Get-Item -LiteralPath $Fixture).Length - $Inspection.ArchiveOffset
  $null = Export-InstallerArchiveRange -Path $Fixture -Offset $Inspection.ArchiveOffset -Length $ArchiveLength `
    -DestinationPath $BareArchive -CollisionAction Error
  $Mismatches = @(foreach ($Negative in $Unrelated, $BareArchive, $Decoy) {
      if (& $Detect -Path $Negative) { 'match' } else { 'mismatch' }
    })
  $Expanded = @(foreach ($Attempt in 1..2) {
      & "$($Parser.Module)\$($Parser.Expand)" -Path $Fixture @Options -CollisionAction Rename
    })
  $ExpectedAssembly = Join-Path $SourceRoot 'Plugins/Installer.Toolkit/Assets/Assemblies/SharpCompress.dll'
  $Family = $Plugin.DumplingsInstallerPlugin.Id
} else {
  $null = & (Join-Path $HostStage 'Import-Plugins.ps1') -Plugin Installer.Toolkit
  $HostArchive = (Get-Command Get-InstallerArchive).Module.Path
  $Runspaces = @(Get-Runspace).InstanceId
  $Descriptor = Import-InstallerFamilyPlugin -Path $Manifest
  $Registry = New-InstallerFamilyRegistry -Plugin $Descriptor
  $Named = @{ Registry = $Registry; Family = $FamilyAlias }

  Push-Location -LiteralPath $WorkDirectory
  try {
    $Probe = Invoke-InstallerFamilyOperation -Path $Fixture @Named -Operation Detect
    $Automatic = Invoke-InstallerFamilyOperation -Path $Fixture -Registry $Registry -Operation Detect
    if ($Automatic.Candidates.Count -ne 1 -or $Automatic.Family -cne $Descriptor.Id) {
      throw 'Automatic detection did not select the SFX family.'
    }
    $Detection = $Probe.Applicability
    $Family = $Probe.Family
    $Mismatches = @(foreach ($Negative in $Unrelated, $BareArchive, $Decoy) {
        (Invoke-InstallerFamilyOperation -Path $Negative @Named -Operation Detect).Applicability
      })
    $Result = Invoke-InstallerFamilyOperation -Path $Fixture @Named -Operation Inspect
    if ($Result.DiagnosticKind) { throw "SFX inspection failed: $($Result.DiagnosticKind) $($Result.DiagnosticMessage)" }
    $Inspection = $Result.Result
    $Options.DestinationPath = './extracted files'
    $Expanded = @(foreach ($Attempt in 1..2) {
        (Invoke-InstallerFamilyOperation -Path $Fixture @Named -Operation Expand -Options $Options).Result
      })
  } finally {
    Pop-Location
  }

  if (Compare-Object $Runspaces @(Get-Runspace).InstanceId) { throw 'Native SFX parsing leaked a runspace.' }
  if ((Get-Command Get-InstallerArchive).Module.Path -ne $HostArchive -or
    (Get-Module -All -Name $Parser.Module, Text, InstallerBridge, InstallerParsers, PackageModule) -or
    (Get-Command -Name $Parser.Probe, $Parser.Inspect, $Parser.Expand -ErrorAction Ignore)) {
    throw 'The plugin changed the host parser or helper command table.'
  }
  $ExpectedAssembly = [IO.Path]::GetFullPath((Join-Path (Split-Path -Parent $Manifest) '../Installer.Toolkit/Assets/Assemblies/SharpCompress.dll'))
}

if ([SharpCompress.Archives.ArchiveFactory].Assembly.Location -ne $ExpectedAssembly) {
  throw "Expected SharpCompress from this installation: $ExpectedAssembly"
}

$Payloads = @(foreach ($File in $Expanded | Sort-Object) {
    $Item = Get-Item -LiteralPath $File
    $Relative = [IO.Path]::GetRelativePath($Destination, $Item.FullName)
    if ([IO.Path]::IsPathRooted($Relative) -or $Relative.Split([IO.Path]::DirectorySeparatorChar)[0] -eq '..') {
      throw "Extraction returned a path outside the caller's destination: $File"
    }
    @{
      Path   = $Relative
      Length = $Item.Length
      Sha256 = (Get-FileHash -LiteralPath $Item.FullName).Hash
    }
  })
$ScratchFiles = @(Get-ChildItem -LiteralPath $WorkDirectory -File)
if ($ScratchFiles.Count) {
  $Details = ($ScratchFiles | ForEach-Object { "$($_.Name) ($($_.Length) bytes)" }) -join ', '
  throw "The SFX parser left scratch files: $Details."
}
@{ Family = $Family; Detection = $Detection; Mismatches = $Mismatches; Inspection = $Inspection; Payloads = $Payloads } |
  ConvertTo-Json -Depth 100 -Compress
