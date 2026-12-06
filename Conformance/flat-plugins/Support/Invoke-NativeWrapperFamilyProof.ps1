#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param(
  [string]$Manifest,
  [string]$Fixture,
  [string]$Mismatch,
  [string]$Payload,
  [string]$Destination,
  [string]$RegistryModule,
  [switch]$OuterOnly
)

$ErrorActionPreference = 'Stop'
$env:PSModulePath = Join-Path $PSHOME 'Modules'
$root = Split-Path -Parent $Manifest
$metadata = (Import-PowerShellDataFile -LiteralPath $Manifest).PrivateData
$native = $metadata.NativeParser
$options = @{ DestinationPath = $Destination; Name = $Payload; MaximumExpandedBytes = 512MB }

if ($RegistryModule) {
  Import-Module -Name (Join-Path $root '../Installer.Toolkit/Libraries/Infrastructure/FileSystem.psm1') -Scope Local
  Import-Module -Name $RegistryModule -Scope Local
  $plugin = Import-InstallerFamilyPlugin -Path $Manifest
  $registry = New-InstallerFamilyRegistry -Plugin $plugin
  $detection = Invoke-InstallerFamilyOperation $Fixture -Registry $registry -Family $plugin.Aliases[0] -Operation Detect
  $negative = Invoke-InstallerFamilyOperation $Mismatch -Registry $registry -Operation Inspect
  $inspection = Invoke-InstallerFamilyOperation $Fixture -Registry $registry -Operation Inspect
  if ($inspection.DiagnosticKind) { throw "Inspection failed: $($inspection.DiagnosticMessage)" }
  $info = $inspection.Result
  $files = (Invoke-InstallerFamilyOperation $Fixture -Registry $registry -Operation Expand -Options $options).Result
  $leaks = @(Get-Module -All | Where-Object { $_.Path -like "$root*Libraries*Installers*" -or $_.Name -in 'InstallerBridge', 'InstallerAnalyzer', 'PackageModule', 'InstallerParsers' })
  if ($leaks) { throw "Parser modules escaped into the host: $($leaks.Name -join ', ')" }
  $probes = @{ Match = $detection.Applicability; Mismatch = $negative.Applicability; Family = $inspection.Family; NegativeInfo = $negative.Result }
} else {
  foreach ($import in $native.Imports) { Import-Module -Name (Join-Path $root $import) -Scope Local -DisableNameChecking }
  $implementation = Import-Module -Name (Join-Path $root "Libraries/Installers/$($native.Module).psm1") -Scope Local -PassThru -DisableNameChecking
  $test = $implementation.ExportedFunctions[$native.Probe]
  $probes = @{ Positive = & $test -Path $Fixture; Negative = & $test -Path $Mismatch }
  $info = if ($metadata.DumplingsInstallerPlugin.Id -eq 'dell-update-package') {
    $dell = Import-Module -Name (Join-Path $root 'Libraries/Installers/DellUpdatePackage.psm1') -Scope Local -PassThru
    & $dell.ExportedFunctions['Get-DellUpdatePackageInfo'] -Path $Fixture -SkipNestedAnalysis:$OuterOnly
  } else {
    & $implementation.ExportedFunctions[$native.Inspect] -Path $Fixture
  }
  $options.CollisionAction = 'Error'
  $files = & $implementation.ExportedFunctions[$native.Expand] -Path $Fixture @options
}

if ($info.NestedInstallerInfo -and $info.NestedInstallerInfo.PSObject.Properties['Path'] -and $info.NestedInstallerInfo.Path) {
  # The full MSI staging path is temporary and differs by invocation.
  $info.NestedInstallerInfo.Path = [IO.Path]::GetFileName($info.NestedInstallerInfo.Path)
}

@{
  Probes = $probes
  Info   = $info
  Files  = @($files | ForEach-Object {
      $file = if ($_ -is [IO.FileInfo]) { $_ } else { Get-Item -LiteralPath $_ }
      @{
        Name   = [IO.Path]::GetRelativePath($Destination, $file.FullName)
        Length = $file.Length
        Sha256 = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
      }
    })
} | ConvertTo-Json -Compress -Depth 100
