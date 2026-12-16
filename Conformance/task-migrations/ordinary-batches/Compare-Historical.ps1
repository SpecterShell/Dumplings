#Requires -Version 7.6
<#
.SYNOPSIS
  Compare staged ordinary lifecycles on their own persisted package state without running task discovery.
.PARAMETER InputDirectory
  One or more directories staged by Prepare-Batches. Each receives a historical-results.json separate from the grouped policy gate.
.DESCRIPTION
  Force the observed version through both verified lifecycle suffixes. Replace enrichment with historical data and record the state, messages and action inputs in memory. This is a submission-input projection, not WinGet manifest generation or a signer or provider replay. Skips are not passes.
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory)][string[]]$InputDirectory,
  [Alias('TaskRoot')][string]$TasksRoot
)

$ErrorActionPreference = 'Stop'
$directories = @(foreach ($path in $InputDirectory) { (Resolve-Path -LiteralPath $path).ProviderPath })
$data = @{ Directories = $directories }
if (-not [string]::IsNullOrWhiteSpace($TasksRoot)) {
  $data['TasksRoot'] = (Resolve-Path -LiteralPath $TasksRoot).ProviderPath
}
$config = New-PesterConfiguration
$config.Run.Container = New-PesterContainer -Path "$PSScriptRoot/Compare-HistoricalCases.ps1" -Data $data
$config.Run.PassThru = $true
$config.TestResult.Enabled = $false
$config.Output.Verbosity = 'Detailed'
$result = Invoke-Pester -Configuration $config
if ($result.Result -ne 'Passed' -or $result.PassedCount -ne $directories.Count) {
  throw 'Historical comparison did not pass for every batch. Check historical-results.json for individual outcomes.'
}
