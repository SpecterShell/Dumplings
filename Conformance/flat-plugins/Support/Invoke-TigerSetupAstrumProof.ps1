#Requires -Version 7.4
# SPDX-License-Identifier: MIT

[CmdletBinding(DefaultParameterSetName = 'Registry')]
param(
  [Parameter(Mandatory)][string]$Manifest,
  [Parameter(Mandatory)][string]$Fixture,
  [Parameter(Mandatory)][string]$Plain,
  [Parameter(Mandatory)][string]$Work,
  [Parameter(Mandatory, ParameterSetName = 'Direct')][string]$DirectRoot,
  [Parameter(Mandatory, ParameterSetName = 'Registry')][string]$HostRoot,
  [string]$PayloadPattern
)

$ErrorActionPreference = 'Stop'
$ErrorView = 'NormalView'
$env:PSModulePath = Join-Path $PSHOME 'Modules'
$null = New-Item -Path $Work -ItemType Directory
Set-Location -LiteralPath $Work
[Environment]::CurrentDirectory = $PSScriptRoot

$data = (Import-PowerShellDataFile -LiteralPath $Manifest).PrivateData
$native = $data.NativeParser
if ($DirectRoot) {
  $Sources = & (Join-Path $DirectRoot '../../Conformance/flat-plugins/Support/Get-StageCheckoutSources.ps1') -Manifest $Manifest -PackageRoot $DirectRoot
  foreach ($module in $native.Imports) { Import-Module -Name $Sources[$module] -DisableNameChecking }
  Import-Module -Name $Sources["Libraries/Installers/$($native.Module).psm1"]
  if ((& $native.Probe -Path $Plain) -or -not (& $native.Probe -Path $Fixture)) { throw 'Direct structural probe returned the wrong verdict.' }
  $info = & $native.Inspect -Path $Fixture
} else {
  # Only the registry and path resolver are loaded in the host. Parser dependencies must come from the plugin.
  foreach ($module in 'FileSystem', 'InstallerFamilyRegistry') {
    Import-Module -Name (Join-Path $HostRoot "Libraries/Infrastructure/$module.psm1") -DisableNameChecking
  }
  $resolver = (Get-Command Resolve-InstallerFileSystemPath).Module.Path
  $plugin = Import-InstallerFamilyPlugin -Path $Manifest
  $registry = New-InstallerFamilyRegistry -Plugin $plugin
  $negative = Invoke-InstallerFamilyOperation -Path $Plain -Registry $registry -Operation Detect
  if ($negative.Applicability -cne 'mismatch' -or $negative.Family -or $negative.Candidates.Count -or $negative.DiagnosticKind) {
    throw 'The staged structural probe misclassified a plain file.'
  }
  $detect = Invoke-InstallerFamilyOperation -Path $Fixture -Registry $registry -Family $native.Aliases[0] -Operation Detect
  $inspect = Invoke-InstallerFamilyOperation -Path $Fixture -Registry $registry -Operation Inspect
  foreach ($result in $detect, $inspect) {
    if ($result.Family -cne $data.DumplingsInstallerPlugin.Id -or $result.Applicability -cne 'match' -or $result.DiagnosticKind) {
      throw "Staged parser did not recognize or inspect '$Fixture': $($result | ConvertTo-Json -Compress -Depth 4)"
    }
  }
  $info = $inspect.Result
}

$projection = $info | Select-Object InstallerType, DisplayName, DisplayVersion, ProductCode, Scope, Architecture,
FormatVersion, FormatProfile, MetadataSchema, Role, FormatCatalogId, ConfigurationProfile, ContainerRoute,
@{ Name = 'CatalogVersion'; Expression = { $_.ParserVersionInfo.CatalogVersion } },
@{ Name = 'PayloadCount'; Expression = { $_.PayloadCatalog.Count } }
$reply = @{ Info = $projection }

function Invoke-ProofExpansion ([hashtable]$Options) {
  if ($DirectRoot) { & $native.Expand -Path $Fixture @Options }
  else { (Invoke-InstallerFamilyOperation -Path $Fixture -Registry $registry -Operation Expand -Options $Options).Result }
}

function Assert-ExpansionLimit ([hashtable]$Options, [string]$Message) {
  try {
    $null = Invoke-ProofExpansion $Options
  } catch {
    if ($_.Exception.Message -notlike $Message) { throw }
    if ((Test-Path -LiteralPath $Options.DestinationPath) -and (Get-ChildItem -LiteralPath $Options.DestinationPath -Recurse -File)) {
      throw 'A bound failure wrote a payload.'
    }
    return
  }
  throw "Extraction unexpectedly succeeded instead of reporting '$Message'."
}

if ($PayloadPattern) {
  # A relative destination exercises path resolution across the private parser runspace.
  $options = @{ DestinationPath = './payload'; Name = $PayloadPattern; CollisionAction = 'Error' }
  $reply.Payload = @(Invoke-ProofExpansion $options | ForEach-Object {
      if ($_.DirectoryName -cne (Join-Path $Work 'payload')) { throw 'Extraction ignored the caller-relative output directory.' }
      [ordered]@{ Name = $_.Name; Length = $_.Length; Sha256 = (Get-FileHash -LiteralPath $_.FullName).Hash }
    })
  if ($native.Module -eq 'TigerSetup') {
    Assert-ExpansionLimit @{ DestinationPath = './byte limit'; Name = $PayloadPattern; CollisionAction = 'Error'; MaximumBytes = 1 } '*total byte limit*'
  } else {
    Assert-ExpansionLimit @{ DestinationPath = './byte limit'; Name = $PayloadPattern; CollisionAction = 'Error'; MaximumExpandedBytes = 1 } '*byte output limit*'
    Assert-ExpansionLimit @{ DestinationPath = './entry limit'; CollisionAction = 'Error'; MaximumEntries = 1 } '*entry limit*'
  }
}

if ($HostRoot) {
  if ((Get-Command Resolve-InstallerFileSystemPath).Module.Path -cne $resolver -or
    (Get-Command $native.Probe, $native.Inspect, $native.Expand, Invoke-InstallerBridgeCommand -ErrorAction SilentlyContinue)) {
    throw 'The native parser changed the host command table.'
  }
  $assetRoot = [IO.Path]::GetFullPath((Join-Path (Split-Path -Parent $Manifest) '../Installer.Toolkit/Assets/Assemblies'))
  foreach ($assembly in 'SharpCompress', 'ZstdSharp') {
    $loaded = [AppDomain]::CurrentDomain.GetAssemblies() | Where-Object { $_.GetName().Name -ceq $assembly }
    if ($loaded -and $loaded.Location -cne (Join-Path $assetRoot "$assembly.dll")) {
      throw "Assembly '$assembly' did not load from the selected store's Toolkit owner."
    }
  }
}

$reply | ConvertTo-Json -Compress -Depth 10
