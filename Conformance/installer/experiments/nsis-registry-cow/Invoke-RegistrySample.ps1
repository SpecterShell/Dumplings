#Requires -Version 7.4
# SPDX-License-Identifier: GPL-3.0-or-later
param (
  [Parameter(Mandatory)][string]$Stage,
  [Parameter(Mandatory)][ValidateSet('Stock', 'Eager', 'Cow')][string]$Mode,
  [string]$InputFile,
  [string]$OutputFile,
  [int]$WarmSamples = 0,
  [switch]$SiblingTest,
  [switch]$ObservedEnumFree
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$env:DUMPLINGS_NSIS_REGISTRY_COW = if ($Mode -ceq 'Cow') { '1' } else { '0' }
$env:DUMPLINGS_NSIS_COW_OBSERVED_ENUM_FREE = if ($ObservedEnumFree -and $Mode -ceq 'Cow') { '1' } else { '0' }
$Clock = [Diagnostics.Stopwatch]::StartNew()
Import-Module (Join-Path $Stage 'Plugins/Installer.Toolkit/Libraries/Infrastructure/InstallerDiagnostics.psm1')
Import-Module (Join-Path $Stage 'Plugins/Installer.NSIS.InProcess/Libraries/Installers/NSIS.psm1')
$ImportMs = $Clock.Elapsed.TotalMilliseconds

if ($SiblingTest) {
  $Simulation = Get-Module -All -Name NSISSimulation | Select-Object -First 1
  & (Join-Path $PSScriptRoot 'Test-Siblings.ps1') $Simulation ($Mode -ceq 'Cow') $ObservedEnumFree.IsPresent | ConvertTo-Json -Compress
  return
}

$Config = Get-Content -LiteralPath $InputFile -Raw | ConvertFrom-Json -AsHashtable
$Options = $Config.Options
$Options.Path = $Config.Path
for ($Index = 0; $Index -le $WarmSamples; $Index++) {
  $Result = $null
  if ($Mode -cne 'Stock') { [Dumplings.InstallerParsers.NSIS.RegistryCow]::Reset() }
  $Allocated = [GC]::GetTotalAllocatedBytes($true)
  $Start = [Diagnostics.Stopwatch]::GetTimestamp()
  $Result = Get-NSISInfo @Options
  $Ms = [Diagnostics.Stopwatch]::GetElapsedTime($Start).TotalMilliseconds
  $Allocated = [GC]::GetTotalAllocatedBytes($true) - $Allocated
  if (@($Result).Count -ne 1 -or -not $Result.ParserVersionInfo) { throw 'Expected one complete NSIS inspection.' }
  $Counters = if ($Mode -cne 'Stock') { [Dumplings.InstallerParsers.NSIS.RegistryCow]::Snapshot() }
  if ($Mode -ceq 'Cow' -and $Counters.SkippedCopies -gt 0 -and $Counters.EnumerationsAfterFork -gt 0) {
    throw 'A shared inspection reached registry enumeration.'
  }
  $Metrics = [ordered]@{
    Sample = $Index; Phase = ($Index -eq 0 ? 'Cold' : 'Warm')
    ImportMs = $ImportMs; ParseMs = $Ms; AllocatedBytes = $Allocated; Counters = $Counters
  } | ConvertTo-Json -Compress
  [Console]::WriteLine($Metrics)
  [Console]::Out.Flush()
  $null = [Console]::ReadLine()
}

$Json = ConvertTo-Json -InputObject $Result -Depth 100 -Compress -WarningAction Stop
[IO.File]::WriteAllText($OutputFile, $Json)
