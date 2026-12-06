#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param (
  [Parameter(Mandatory)][string]$ToolkitStage,
  [string]$BurnModule,
  [string]$Fixture,
  [string]$Scratch
)

$ErrorActionPreference = 'Stop'
$env:PSModulePath = Join-Path $PSHOME 'Modules'
Set-Location -LiteralPath $PSScriptRoot
[Environment]::CurrentDirectory = $PSScriptRoot

$null = & (Join-Path $ToolkitStage 'Import-Plugins.ps1') -Plugin Installer.Toolkit
$Toolkit = Join-Path $ToolkitStage 'Plugins/Installer.Toolkit'
$RegistryPath = Join-Path $Toolkit 'Libraries/Infrastructure/InstallerFamilyRegistry.psm1'
if ((Get-Command Import-InstallerFamilyPlugin).Module.Path -ne $RegistryPath) {
  throw 'The registry was not loaded from the isolated Toolkit stage.'
}

function Assert-AssemblyLocation([string]$Root, [string]$TypeName, [string]$Name) {
  $Type = ([Management.Automation.PSTypeName]$TypeName).Type
  if (!$Type -or $Type.Assembly.Location -ne (Join-Path $Root "Assets/Assemblies/$Name")) {
    throw "'$TypeName' did not load from the isolated module at '$Root'."
  }
}

if (!$BurnModule) {
  $PowerShell = Join-Path $PSHOME 'pwsh.exe'
  if (!(Get-PELayout -Path $PowerShell) -or !(Get-PEArchitectureInfo -Path $PowerShell).NativeArchitecture -or
    (Get-Command Get-PEArchitectureInfo).Module.Path -ne (Join-Path $Toolkit 'Libraries/Infrastructure/PEArchitecture.psm1')) {
    throw 'Toolkit could not read a PE image and its architecture.'
  }
  Import-InstallerArchiveDependency
  Import-CabinetDependency
  Assert-AssemblyLocation $Toolkit 'ZstdSharp.Decompressor' 'ZstdSharp.dll'
  Assert-AssemblyLocation $Toolkit 'SharpCompress.Archives.ArchiveFactory' 'SharpCompress.dll'
  Assert-AssemblyLocation $Toolkit 'Microsoft.Deployment.Compression.ArchiveInfo' 'Microsoft.Deployment.Compression.dll'
  Assert-AssemblyLocation $Toolkit 'Microsoft.Deployment.Compression.Cab.CabInfo' 'Microsoft.Deployment.Compression.Cab.dll'
  'ok'
  return
}

$null = [IO.Directory]::CreateDirectory($Scratch)
$env:TEMP = $env:TMP = $Scratch
$Descriptor = Import-InstallerFamilyPlugin -Path (Join-Path $BurnModule 'Installer.Burn.psd1')
$Registry = New-InstallerFamilyRegistry -Plugin $Descriptor
$MismatchPath = Join-Path $Scratch 'markers.exe'
[IO.File]::WriteAllText($MismatchPath, 'MZ .wixburn')
$Mismatch = Invoke-InstallerFamilyOperation -Path $MismatchPath -Registry $Registry -Family burn -Operation Detect
$Detection = Invoke-InstallerFamilyOperation -Path $Fixture -Registry $Registry -Operation Detect
$Request = @{ Path = $Fixture; Registry = $Registry; Family = 'WiX Burn' }
$Inspection = Invoke-InstallerFamilyOperation @Request -Operation Inspect
$Extraction = Invoke-InstallerFamilyOperation @Request -Operation Expand -Options @{
  DestinationPath = $Scratch; CollisionAction = 'Error'; Name = 'GrammarlyInstaller_x64.msi'
}
if ($Mismatch.Applicability -ne 'mismatch' -or ($Detection.Candidates -join ',') -ne 'burn' -or
  $Inspection.Applicability -ne 'match' -or $Extraction.Applicability -ne 'match' -or
  $Inspection.DiagnosticKind -or $Extraction.DiagnosticKind) {
  throw "Unexpected Burn result: mismatch=$($Mismatch.Applicability), detect=$($Detection.Candidates), inspect=$($Inspection.DiagnosticMessage), expand=$($Extraction.DiagnosticMessage)"
}
$Files = @($Extraction.Result)
if ($Files.Count -ne 1) { throw "Expected one Burn payload, found $($Files.Count)." }
Assert-AssemblyLocation ([IO.Path]::GetFullPath((Join-Path $BurnModule '../Installer.Toolkit'))) 'Microsoft.Deployment.Compression.Cab.CabInfo' 'Microsoft.Deployment.Compression.Cab.dll'
if (Get-Module -All -Name PackageModule, InstallerParsers, InstallerBridge, Burn, BurnNative) {
  throw 'A parser, worker, or umbrella module leaked into the Toolkit host.'
}
[ordered]@{
  InstallerType  = $Inspection.Result.InstallerType
  DisplayName    = $Inspection.Result.DisplayName
  DisplayVersion = $Inspection.Result.DisplayVersion
  Name           = $Files[0].Name
  Length         = $Files[0].Length
  Sha256         = (Get-FileHash -LiteralPath $Files[0].FullName).Hash
} | ConvertTo-Json -Compress
