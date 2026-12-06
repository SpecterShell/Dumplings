#Requires -Version 7.4
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
Run the same verified installer traces through the four standalone replay builds.
.PARAMETER Capture
Directories produced by Capture-Trace.ps1. Verification is repeated before timing.
.PARAMETER Build
Build directory containing nsis-replay-rust.exe and csharp/{il,r2r,aot}/NsisReplay.exe.
.PARAMETER Destination
New evidence directory; reruns must use a new name.
.PARAMETER Rounds
Fresh-process rounds for each configuration.
.PARAMETER Case
Optional subset of captured fixture directory names.
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory)][string[]]$Capture,
  [Parameter(Mandatory)][string]$Build,
  [Parameter(Mandatory)][string]$Destination,
  [ValidateRange(1, 100)][int]$Rounds = 3,
  [string[]]$Case
)
$ErrorActionPreference = 'Stop'
$dest = (New-Item -ItemType Directory -Path $Destination).FullName
$engines = @{
  Rust       = Join-Path $Build 'nsis-replay-rust.exe'
  CSharp     = Join-Path $Build 'csharp/il/NsisReplay.exe'
  ReadyToRun = Join-Path $Build 'csharp/r2r/NsisReplay.exe'
  NativeAOT  = Join-Path $Build 'csharp/aot/NsisReplay.exe'
}
$binaries = foreach ($e in $engines.Values) {
  Get-Item -LiteralPath $e
  if ($e -eq $engines.CSharp -or $e -eq $engines.ReadyToRun) { Get-Item -LiteralPath ([IO.Path]::ChangeExtension($e, '.dll')) }
}
$binaries | Get-FileHash | Export-Csv -LiteralPath (Join-Path $dest 'builds.csv') -NoTypeInformation
$cases = @(Get-ChildItem -LiteralPath $Capture -Directory | Where-Object { (Test-Path -LiteralPath (Join-Path $_.FullName 'input.json')) -and (-not $Case -or $_.Name -in $Case) })
if (-not $cases.Count -or ($Case -and @($Case | Where-Object { $_ -notin $cases.Name }).Count)) { throw 'No matching complete capture set.' }
if (@($cases.Name | Sort-Object -Unique).Count -ne $cases.Count) { throw 'Supply only one capture per case.' }
foreach ($entry in $cases) {
  $checked = & (Join-Path $PSScriptRoot 'Capture-Verify.ps1') -CaseDirectory $entry.FullName
  if (-not $checked.FullNativeJsonParity -or $checked.NonTargetMergeInputsReused) { throw "Trace cannot replay in isolation: $entry" }
  Copy-Item -LiteralPath (Join-Path $entry.FullName 'verification.json') -Destination (Join-Path $dest "$($entry.Name)-verification.json")
  $configurations = @(@{ Runs = 1; Children = 1 }, @{ Runs = 2000; Children = 1 }, @{ Runs = 2000; Children = 2 })
  foreach ($config in $configurations) {
    $null = & (Join-Path $PSScriptRoot 'Measure-BranchReplay.ps1') -Engine $engines -Trace (Join-Path $entry.FullName 'trace.tsv') -Iterations $config.Runs -Concurrency $config.Children -Rounds $Rounds -OutputDirectory (Join-Path $dest "$($entry.Name)-$($config.Children)x$($config.Runs)")
  }
}
$control = Join-Path $dest 'control.tsv'
& (Join-Path $PSScriptRoot 'New-ReplayControl.ps1') -OutputFile $control
$null = & (Join-Path $PSScriptRoot 'Measure-BranchReplay.ps1') -Engine $engines -Trace $control -Iterations 200 -Rounds $Rounds -OutputDirectory (Join-Path $dest 'synthetic-1x200')
& (Join-Path $PSScriptRoot 'Get-ReplaySummary.ps1') -Path (Join-Path $dest '*/measurements.csv') | Export-Csv -LiteralPath (Join-Path $dest 'summary.csv') -NoTypeInformation
Get-Item -LiteralPath (Join-Path $dest 'summary.csv')
