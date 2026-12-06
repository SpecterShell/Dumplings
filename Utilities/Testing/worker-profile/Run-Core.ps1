#Requires -Version 7.4
# SPDX-License-Identifier: MIT
param ([string]$Runner, [string]$Preset, [int]$Workers, [int]$Count)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
function global:Install-Module { throw 'Offline profile cannot install prerequisites.' }
$tasks = @(& $Runner -PresetPath $Preset -ThrottleLimit $Workers -PassThru -MeasurePerformance)
if ($tasks.Count -ne $Count -or @($tasks | Where-Object { !$_.InvocationSucceeded -or $_.InvocationSkipped }).Count) {
  throw "Expected $Count successful profile tasks."
}
if (Test-Path -LiteralPath $Global:DumplingsCache) { throw 'The Core installer cache survived shutdown.' }
