#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param(
  [string]$Manifest,
  [string]$Stage,
  [string]$Fixture,
  [string]$Family,
  [string]$WorkDirectory,
  [string]$Selector,
  [string]$RawSelector,
  [switch]$LocalSources
)

$ErrorActionPreference = 'Stop'
Add-Type -Path (Join-Path $PSScriptRoot 'ChildProcessLimit.cs')
[Dumplings.Conformance.ChildProcessLimit]::BlockInCurrentProcess()
$Start = [Diagnostics.ProcessStartInfo]::new((Join-Path $PSHOME 'pwsh.exe'), '-NoProfile -NonInteractive -Command "exit 0"')
$Start.UseShellExecute = $false
$Child = $ChildCreationError = $null
try {
  $Child = [Diagnostics.Process]::Start($Start)
} catch [ComponentModel.Win32Exception] {
  $ChildCreationError = $_.Exception.NativeErrorCode
}
if ($Child) {
  $Child.Dispose()
  throw 'The proof process was able to start a child.'
}
if ($ChildCreationError -ne 1816) { throw "Expected a child process quota denial; got Win32 error $ChildCreationError." }

$null = & (Join-Path $Stage 'Import-Plugins.ps1') -Plugin Installer.Toolkit
$FileSystemPath = (Get-Command Resolve-InstallerFileSystemPath).Module.Path
$Runspaces = @(Get-Runspace).InstanceId
$Descriptor = Import-InstallerFamilyPlugin -Path $Manifest
$Registry = New-InstallerFamilyRegistry -Plugin $Descriptor
$Request = @{ Path = $Fixture; Registry = $Registry; Family = $Family }

function Invoke-ProofOperation ([string]$Operation, [hashtable]$Options = @{}) {
  Invoke-InstallerFamilyOperation @Request -Operation $Operation -Options $Options
}

function Get-ProofExpansionFailure ([hashtable]$Options) {
  try { $null = Invoke-ProofOperation Expand $Options }
  catch {
    $Failure = $_.Exception
    if ($Failure -is [Management.Automation.MethodInvocationException] -and $Failure.InnerException) {
      $Failure = $Failure.InnerException
    }
    return $Failure.Message
  }
  throw 'The Expand operation unexpectedly succeeded.'
}

Push-Location -LiteralPath $WorkDirectory
try {
  if ($PWD.ProviderPath -eq [Environment]::CurrentDirectory) { throw 'Expected different caller and process working directories.' }
  $Detection = Invoke-ProofOperation Detect
  $Inspection = Invoke-ProofOperation Inspect
  if ($Inspection.DiagnosticKind) { throw "Inspection is $($Inspection.DiagnosticKind): $($Inspection.DiagnosticMessage)" }
  Set-Content -LiteralPath './unrelated.exe' -Value 'Not a Windows installer'
  $Result = @{
    ChildCreationError = $ChildCreationError
    Detection          = $Detection
    AutoCandidates     = (Invoke-InstallerFamilyOperation -Path $Fixture -Registry $Registry -Operation Detect).Candidates
    Negative           = (Invoke-InstallerFamilyOperation -Path './unrelated.exe' -Registry $Registry -Operation Detect).Applicability
    Inspection         = $Inspection.Result
  }
  if ($Descriptor.Operations.Contains('FormatInfo')) { $Result.FormatInfo = (Invoke-ProofOperation FormatInfo).Result }

  $Expand = @{ DestinationPath = './installed files'; Name = $Selector; MaximumExpandedBytes = 64MB }
  $InstalledCount = if ($LocalSources) { 1 } else { 2 }
  foreach ($Attempt in 1..$InstalledCount) {
    $Expanded = (Invoke-ProofOperation Expand $Expand).Result
    $ExpectedDirectory = Join-Path $WorkDirectory 'installed files'
    if ($Descriptor.Id -eq 'qt-installer-framework') {
      if ($Expanded -cne $ExpectedDirectory) { throw 'Qt expansion did not return the resolved destination.' }
    } elseif ($Expanded -isnot [IO.FileInfo] -or $Expanded.Directory.FullName -ne $ExpectedDirectory) {
      throw 'Setup Factory expansion did not return the extracted file.'
    }
  }
  if ($RawSelector) {
    $null = Invoke-ProofOperation Expand @{ DestinationPath = './raw entries'; Name = $RawSelector; RawEntries = $true; MaximumExpandedBytes = 64MB }
  }
  if ($LocalSources) {
    $null = Invoke-ProofOperation Expand @{
      DestinationPath = './local packages'; Name = 'conformance-payload.txt'
      RepositoryPath = './local repository'; PackagePath = './explicit package.zip'; MaximumExpandedBytes = 64MB
    }
    Copy-Item -LiteralPath $Fixture -Destination './not a data sidecar.dat'
    $WrongCookie = Get-ProofExpansionFailure @{
      DestinationPath = './wrong cookie'; Name = '__no_embedded_match__'; DataPath = './not a data sidecar.dat'; MaximumExpandedBytes = 64MB
    }
    if ($WrongCookie -notlike '*does not contain a DAT cookie*') { throw "Unexpected Qt DAT rejection: $WrongCookie" }
  }
  if (-not $LocalSources) {
    $Result.PromptFailure = Get-ProofExpansionFailure @{ DestinationPath = './prompt'; Name = $Selector; CollisionAction = 'Prompt' }
    $Result.LimitFailure = Get-ProofExpansionFailure @{ DestinationPath = './bounded'; Name = $Selector; MaximumExpandedBytes = 1 }
    if (Test-Path -LiteralPath './prompt') { throw 'A rejected Prompt request created its destination.' }
  }
} finally {
  Pop-Location
}

if ((Get-Command Resolve-InstallerFileSystemPath).Module.Path -cne $FileSystemPath -or
  (Get-Module -All -Name QtInstallerFramework, SetupFactory, PackageModule, InstallerParsers, InstallerBridge) -or
  (Get-Command Invoke-IndependentInstallerCommand -ErrorAction Ignore)) {
  throw 'The independent plugin leaked parser modules or changed the host command table.'
}
if (Compare-Object $Runspaces @(Get-Runspace).InstanceId) { throw 'The independent plugin leaked a runspace.' }
$Result | ConvertTo-Json -Compress -Depth 100
