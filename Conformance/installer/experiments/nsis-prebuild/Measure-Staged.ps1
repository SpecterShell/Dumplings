#Requires -Version 7.4
# SPDX-License-Identifier: MIT
param(
  [Parameter(Mandatory)][string]$Stage,
  [Parameter(Mandatory)][string]$Fixture,
  [Parameter(Mandatory)][string]$Key,
  [Parameter(Mandatory)][ValidateSet('Timing', 'Parity')][string]$Mode,
  [Parameter(Mandatory)][string]$Record,
  [ValidateRange(0, 10)][int]$WarmCalls = 1
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$env:DUMPLINGS_TEST_OFFLINE = '1'
. (Join-Path $PSScriptRoot 'Get-LoadWitness.ps1')
$Definition = (Import-PowerShellDataFile -LiteralPath (Join-Path $PSScriptRoot 'Fixtures.psd1')).Fixtures | Where-Object Key -CEQ $Key
if (!$Definition) { throw "No fixture definition for $Key" }
$Options = $Definition.Options
function Initialize-Parser {
  Import-Module (Join-Path $Stage 'Plugins/Installer.NSIS.InProcess/Installer.NSIS.InProcess.psd1') -Global -ErrorAction Stop
}

function Invoke-Parser {
  Invoke-NSISInstallerCommand -Command Get-NSISInfo -Path $Fixture -Options $Options
}

if ($Mode -eq 'Parity') {
  Initialize-Parser
  $Result = Invoke-Parser
  if ($Result.InstallerType -cne 'nullsoft') { throw "Unexpected result for $Key " }
  ConvertTo-Json -InputObject $Result -Compress -Depth 100 -WarningAction Stop | Set-Content -LiteralPath $Record -NoNewline
  return
}

$Process = [Diagnostics.Process]::GetCurrentProcess()
$Rows = @(for ($Index = 0; $Index -le $WarmCalls; $Index++) {
    $Process.Refresh()
    $Cpu = $Process.TotalProcessorTime
    $Allocation = [GC]::GetTotalAllocatedBytes($true)
    $Begin = [Diagnostics.Stopwatch]::GetTimestamp()
    if (!$Index) { Initialize-Parser }
    $null = Invoke-Parser
    $End = [Diagnostics.Stopwatch]::GetTimestamp()
    $Allocated = [GC]::GetTotalAllocatedBytes($true) - $Allocation
    $Process.Refresh()
    [ordered]@{
      Phase = $Index ? 'Warm' : 'Cold'; Index = $Index; BeginTicks = $Begin; EndTicks = $End
      ElapsedMs = [Diagnostics.Stopwatch]::GetElapsedTime($Begin, $End).TotalMilliseconds
      HostCpuMs = ($Process.TotalProcessorTime - $Cpu).TotalMilliseconds
      HostAllocatedBytes = $Allocated; HostLifetimeWorkingSetPeakBytes = $Process.PeakWorkingSet64
    }
  })
[ordered]@{
  Pid = $PID; Frequency = [Diagnostics.Stopwatch]::Frequency; Samples = $Rows; Loaded = @(Get-LoadWitness)
} | ConvertTo-Json -Compress -Depth 10 | Set-Content -LiteralPath $Record -NoNewline
