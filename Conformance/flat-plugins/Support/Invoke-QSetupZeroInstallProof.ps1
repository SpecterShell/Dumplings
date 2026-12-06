#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param(
  [string]$Manifest,
  [string]$Fixture,
  [string]$Mismatch,
  [string]$Payload,
  [string]$Destination,
  [string]$RegistryModule
)

$ErrorActionPreference = 'Stop'
$env:PSModulePath = Join-Path $PSHOME 'Modules'
$root = Split-Path -Parent $Manifest
$data = (Import-PowerShellDataFile -LiteralPath $Manifest).PrivateData
$parser = $data.NativeParser
$options = @{ DestinationPath = $Destination; Name = $Payload; MaximumExpandedBytes = 32MB }

if ($RegistryModule) {
  Import-Module -Name (Join-Path $root '../Installer.Toolkit/Libraries/Infrastructure/FileSystem.psm1') -Scope Local
  Import-Module -Name $RegistryModule -Scope Local
  $plugin = Import-InstallerFamilyPlugin -Path $Manifest
  $registry = New-InstallerFamilyRegistry -Plugin $plugin
  $detected = Invoke-InstallerFamilyOperation $Fixture -Registry $registry -Family $plugin.Aliases[0] -Operation Detect
  $auto = Invoke-InstallerFamilyOperation $Fixture -Registry $registry -Operation Detect
  $rejected = Invoke-InstallerFamilyOperation $Mismatch -Registry $registry -Operation Inspect
  $inspected = Invoke-InstallerFamilyOperation $Fixture -Registry $registry -Operation Inspect
  if ($inspected.DiagnosticKind) { throw "Inspection failed: $($inspected.DiagnosticMessage)" }
  $info = $inspected.Result
  $files = (Invoke-InstallerFamilyOperation $Fixture -Registry $registry -Operation Expand -Options $options).Result
  if (Get-Module -All -Name PackageModule, InstallerParsers, InstallerBridge, QSetup, QSetupNative, ZeroInstall) {
    throw 'A native parser or umbrella module leaked into the host.'
  }
  $probeResult = @{
    Named          = $detected.Applicability
    Auto           = $auto.Family
    Candidates     = $auto.Candidates
    Mismatch       = $rejected.Applicability
    MismatchResult = $rejected.Result
  }
} else {
  foreach ($import in $parser.Imports) { Import-Module -Name (Join-Path $root $import) -Scope Local -DisableNameChecking }
  $native = Import-Module -Name (Join-Path $root "Libraries/Installers/$($parser.Module).psm1") -Scope Local -PassThru -DisableNameChecking
  $probe = $native.ExportedFunctions[$parser.Probe]
  $probeResult = @{ Positive = & $probe -Path $Fixture; Negative = & $probe -Path $Mismatch }
  $info = & $native.ExportedFunctions[$parser.Inspect] -Path $Fixture
  $options.CollisionAction = 'Error'
  $files = & $native.ExportedFunctions[$parser.Expand] -Path $Fixture @options
}

@{
  Matches = $probeResult
  Info    = $info
  Files   = @($files | ForEach-Object {
      @{
        Name   = [IO.Path]::GetRelativePath($Destination, $_.FullName)
        Length = $_.Length
        Sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash
      }
    })
} | ConvertTo-Json -Compress -Depth 100
