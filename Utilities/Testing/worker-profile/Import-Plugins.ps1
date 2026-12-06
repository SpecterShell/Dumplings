# SPDX-License-Identifier: MIT
param ([string[]]$Plugin)

$profilePluginStarted = [Diagnostics.Stopwatch]::GetTimestamp()
$profileImports = [Collections.Generic.List[object]]::new()
try { . (Join-Path $PSScriptRoot 'Import-Plugins.original.ps1') @PSBoundParameters -ImportTiming $profileImports }
finally {
  $Global:DumplingsSessionStorage['ProfilePluginImportMs'] = [Diagnostics.Stopwatch]::GetElapsedTime($profilePluginStarted).TotalMilliseconds
  $Global:DumplingsSessionStorage['ProfileImports'] = $profileImports.ToArray()
}
