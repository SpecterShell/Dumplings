#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param (
  [Parameter(Mandatory)][string]$Stage,
  [Parameter(Mandatory)][string]$Installer,
  [Parameter(Mandatory)][string]$OutputPath,
  [Parameter(Mandatory)][ValidateSet('Stock', 'Managed', 'Rust')][string]$Mode,
  [Parameter(Mandatory)][string]$BuildPath,
  [string]$Scope,
  [int]$WarmSamples
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$clock = [Diagnostics.Stopwatch]::StartNew()
if ($Mode -ne 'Stock') { Add-Type -Path (Join-Path $BuildPath 'RegistryProjection.dll') }
if ($Mode -eq 'Rust') { [NsisIntegration.RegistryProjection]::LoadRust((Join-Path $BuildPath 'RegistryProjectionRust.dll')) }

# The NSIS module loads its Toolkit dependencies once for these warm calls.
Import-Module (Join-Path $Stage 'Plugins/Installer.NSIS.InProcess/Libraries/Installers/NSIS.psm1') -Force
$simulation = Get-Module -All -Name NSISSimulation
$importMs = $clock.Elapsed.TotalMilliseconds
$options = @{ Path = $Installer; Architecture = 'x64' }
if ($Scope) { $options.Scope = $Scope }

$samples = foreach ($index in 0..$WarmSamples) {
  if ($Mode -ne 'Stock') {
    & $simulation { $Script:IntegrationCalls = 0; $Script:IntegrationRows = 0; $Script:IntegrationKept = 0 }
  }
  $timer = [Diagnostics.Stopwatch]::StartNew()
  $result = Get-NSISInfo @options
  $parseMs = $timer.Elapsed.TotalMilliseconds
  if (@($result).Count -ne 1 -or !$result.DisplayName) { throw 'Expected one complete NSIS installer record.' }
  $counters = if ($Mode -ne 'Stock') {
    & $simulation { @{ Calls = $Script:IntegrationCalls; Rows = $Script:IntegrationRows; Kept = $Script:IntegrationKept } }
  }
  if ($Mode -ne 'Stock' -and $counters.Rows -eq 0) { throw 'The native projection did not process registry writes.' }
  $file = Join-Path $OutputPath "sample-$index.json"
  $json = ConvertTo-Json -InputObject $result -Depth 100 -Compress -WarningAction Stop
  [IO.File]::WriteAllText($file, $json)
  @{ Phase = if ($index -eq 0) { 'First' } else { 'Warm' }; ParseMs = $parseMs; File = $file; Counters = $counters }
}
@{ ImportMs = $importMs; Samples = @($samples) } | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $OutputPath 'samples.json')
