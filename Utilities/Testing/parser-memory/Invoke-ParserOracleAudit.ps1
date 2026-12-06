#Requires -Version 7.4
<#
.SYNOPSIS
  Run an isolated static Inspect, Expand, and 3rd-party oracle correctness audit across pinned installer families.
.DESCRIPTION
  Never executes any installer or extracted payload. Verifies fixture SHA-256 pins, checks Inspect JSON
  serializability and scratch-tree hygiene, hashes Dumplings Expand outputs, and cross-checks against
  static host extractors (innoextract, lessmsi, 7z, ZipFile) when available.
#>
[CmdletBinding()]
param (
  [Parameter(Mandatory)][string]$OutputDirectory,
  [string]$FixtureRoot,
  [string]$FixtureCatalog = (Join-Path $PSScriptRoot '../performance/InstallerFixturePins.psd1'),
  [string[]]$Family,
  [string]$PerfRunDirectory,
  [ValidateRange(15, 600)][int]$TimeoutSeconds = 180,
  [switch]$SkipExpand,
  [switch]$SkipOracle
)

$ErrorActionPreference = 'Stop'
$Repository = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')).ProviderPath
. (Join-Path $Repository 'Utilities/Testing/performance/InstallerProfile.Common.ps1')

if (!$FixtureRoot) {
  $FixtureRoot = if ($env:DUMPLINGS_TEST_FIXTURE_ROOT) { $env:DUMPLINGS_TEST_FIXTURE_ROOT } else { Join-Path $Repository '../Dumplings-TestFixtures' }
}
$FixtureRoot = (Resolve-Path -LiteralPath $FixtureRoot).ProviderPath
$Output = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory)
if (Test-Path -LiteralPath $Output) { throw "Choose a new output directory: $Output" }
$null = New-Item -ItemType Directory -Path $Output

$Pins = Import-PowerShellDataFile -LiteralPath $FixtureCatalog
$Discovery = @(Get-InstallerProfileRoutes $Repository)
$Registry = Join-Path $Repository 'Modules/Dumplings.Plugins/Plugins/Installer.Toolkit/Libraries/Infrastructure/InstallerFamilyRegistry.psm1'
$Worker = Join-Path $PSScriptRoot 'Invoke-ParserOracleAuditCase.ps1'

$Requested = @($Family -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Sort-Object -Unique)
$Selected = if ($Requested.Count) { $Requested } else { @($Discovery.Family | Sort-Object -Unique) }

$Results = [Collections.Generic.List[object]]::new()
foreach ($Name in ($Selected | Sort-Object -Unique)) {
  if (!$Pins.ContainsKey($Name)) {
    $Results.Add([ordered]@{ Family = $Name; Status = 'FixtureNotPinned' })
    continue
  }
  $ReuseStage = $null
  if ($PerfRunDirectory) {
    $Candidate = Join-Path $PerfRunDirectory "$Name/attempt-1/stage"
    if (Test-Path -LiteralPath $Candidate -PathType Container) { $ReuseStage = (Resolve-Path -LiteralPath $Candidate).ProviderPath }
  }
  $CaseDir = [IO.Directory]::CreateDirectory((Join-Path $Output $Name)).FullName
  $CasePath = Join-Path $CaseDir 'case.json'
  Write-InstallerProfileJson ([ordered]@{
      Family         = $Name
      Pin            = $Pins[$Name]
      FixtureRoot    = $FixtureRoot
      Repository     = $Repository
      RegistryModule = if ($PerfRunDirectory -and (Test-Path -LiteralPath (Join-Path $PerfRunDirectory 'InstallerFamilyRegistry.psm1'))) { (Resolve-Path -LiteralPath (Join-Path $PerfRunDirectory 'InstallerFamilyRegistry.psm1')).ProviderPath } else { $Registry }
      ReuseStagePath = $ReuseStage
      SkipExpand     = [bool]$SkipExpand
      SkipOracle     = [bool]$SkipOracle
    }) $CasePath

  $Psi = [Diagnostics.ProcessStartInfo]::new((Join-Path $PSHOME 'pwsh.exe'))
  $Psi.UseShellExecute = $false
  $Psi.CreateNoWindow = $true
  $Psi.RedirectStandardOutput = $true
  $Psi.RedirectStandardError = $true
  foreach ($Arg in @('-NoLogo', '-NoProfile', '-NonInteractive', '-File', $Worker, '-CasePath', $CasePath, '-AttemptDirectory', $CaseDir)) {
    $Psi.ArgumentList.Add($Arg)
  }
  $Proc = [Diagnostics.Process]::Start($Psi)
  $OutTask = $Proc.StandardOutput.ReadToEndAsync()
  $ErrTask = $Proc.StandardError.ReadToEndAsync()
  $TimedOut = !$Proc.WaitForExit($TimeoutSeconds * 1000)
  if ($TimedOut) {
    try { $Proc.Kill($true) } catch {}
    $null = $Proc.WaitForExit(5000)
  }
  $OutText = if ($OutTask.Wait(3000)) { $OutTask.GetAwaiter().GetResult() } else { '' }
  $ErrText = if ($ErrTask.Wait(3000)) { $ErrTask.GetAwaiter().GetResult() } else { '' }
  [IO.File]::WriteAllText((Join-Path $CaseDir 'Stdout.log'), $OutText)
  [IO.File]::WriteAllText((Join-Path $CaseDir 'Stderr.log'), $ErrText)
  $ExitCode = $Proc.ExitCode
  $Proc.Dispose()

  $AuditFile = Join-Path $CaseDir 'audit.json'
  $Result = if (!$TimedOut -and (Test-Path -LiteralPath $AuditFile)) {
    Get-Content -LiteralPath $AuditFile -Raw | ConvertFrom-Json -AsHashtable
  } else {
    [ordered]@{
      Family = $Name
      Status = if ($TimedOut) { 'TimedOut' } else { 'WorkerFailed' }
      Detail = if ($TimedOut) { "Timed out after $TimeoutSeconds seconds." } else { "Worker exited ($ExitCode) without audit.json." }
    }
  }
  $Results.Add($Result)
  Write-Host ("{0}: {1} | JsonOk={2} | Leaks={3} | Expand={4} ({5} files) | Oracle={6}/{7} (match={8})" -f `
      $Name, $Result.Status, $Result.InspectJsonSerializable, $Result.InspectScratchLeaks, `
      $Result.ExpandStatus, $Result.ExpandFileCount, $Result.OracleTool, $Result.OracleStatus, $Result.OracleMatchedSha256)
}

$Sorted = @($Results | Sort-Object Family)
Write-InstallerProfileJson $Sorted (Join-Path $Output 'oracle-audit.json') -Depth 14

$Rows = foreach ($R in $Sorted) {
  [pscustomobject]@{
    Family                  = $R.Family
    Status                  = $R.Status
    Plugin                  = $R.Plugin
    InspectSucceeded        = $R.InspectSucceeded
    InspectJsonSerializable = $R.InspectJsonSerializable
    InspectJsonError        = $R.InspectJsonError
    InspectScratchLeaks     = $R.InspectScratchLeaks
    HasExpandOperation      = $R.HasExpandOperation
    CanExpandReported       = $R.CanExpandReported
    ExpandStatus            = $R.ExpandStatus
    ExpandMs                = if ($null -ne $R.ExpandMs) { [math]::Round([double]$R.ExpandMs, 1) } else { $null }
    ExpandFileCount         = $R.ExpandFileCount
    ExpandTotalBytes        = $R.ExpandTotalBytes
    ExpandManifestSha256    = $R.ExpandManifestSha256
    ExpandScratchLeaks      = $R.ExpandScratchLeaks
    ExpandError             = $R.ExpandError
    OracleTool              = $R.OracleTool
    OracleStatus            = $R.OracleStatus
    OracleFileCount         = $R.OracleFileCount
    OracleMatchedSha256     = $R.OracleMatchedSha256
    OracleDumplingsOnly     = $R.OracleDumplingsOnly
    OracleOnly              = $R.OracleOnly
    OracleNotes             = ($R.OracleNotes -join '; ')
    Detail                  = $R.Detail
  }
}
$Rows | Export-Csv -LiteralPath (Join-Path $Output 'oracle-audit.csv') -NoTypeInformation
$Rows | Format-Table Family, Status, InspectJsonSerializable, InspectScratchLeaks, ExpandStatus, ExpandFileCount, OracleTool, OracleMatchedSha256 -AutoSize
