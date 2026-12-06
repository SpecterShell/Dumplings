#Requires -Version 7.4
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
  Profile a checkout plugin selection in fresh PowerShell processes.
.PARAMETER Destination
  New directory for aggregate import timing and module names.
.PARAMETER Plugin
  Explicit checkout plugin IDs to load.
.PARAMETER Rounds
  Number of separate processes to start. This does not clear the filesystem cache.
#>
[CmdletBinding()]
param ([Parameter(Mandatory)][string]$Destination, [Parameter(Mandatory)][string[]]$Plugin, [ValidateRange(1, 30)][int]$Rounds = 5)

$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
$output = (New-Item -ItemType Directory -Path $Destination).FullName
$preset = & "$repo/Utilities/Testing/New-DumplingsTestPreset.ps1" -Path "$output/Runner.yaml" -Store @{ checkout = "$repo/Modules/Dumplings.Plugins" } -Plugin $Plugin
$runs = foreach ($round in 1..$Rounds) {
  $worker = & (Join-Path $PSHOME 'pwsh.exe') -NoProfile -NonInteractive -Command {
    param($Root, $Preset)
    $ErrorActionPreference = 'Stop'
    Import-Module powershell-yaml, "$Root/Core/Libraries/PluginStore.psm1" -ErrorAction Stop
    $plan = Get-DumplingsPluginLoadPlan -Path $Preset
    $timer = [Diagnostics.Stopwatch]::StartNew()
    . Import-DumplingsPluginLoadPlan -Plan $plan
    $total = $timer.Elapsed.TotalMilliseconds
    [pscustomobject]@{ Total = $total; Plugins = @($plan.Entries.Id); Modules = @((Get-Module -All).Name | Sort-Object -Unique) } | ConvertTo-Json -Depth 4 -Compress
  } -args $repo, $preset
  if ($LASTEXITCODE) { throw "Checkout import failed in round $round." }
  $sample = $worker | ConvertFrom-Json
  $sample | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $output "round-$round.json")
  $sample
}
ConvertTo-Json -InputObject @($runs) -Depth 7 | Set-Content -LiteralPath (Join-Path $output 'measurements.json')
$runs
