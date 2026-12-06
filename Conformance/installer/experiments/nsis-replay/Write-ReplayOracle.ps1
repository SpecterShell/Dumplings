#Requires -Version 7.4
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
Write canonical registry projections independently of either timed engine.
.PARAMETER Trace
Tab-separated integer operations. State zero exists before the first event.
.PARAMETER OutputFile
New or replaced UTF-8 file. Each merge and final live state has a sorted row.
#>
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Trace, [Parameter(Mandatory)][string]$OutputFile)

$ErrorActionPreference = 'Stop'
$states = @{ ([uint64]0) = @{} }
$writer = [IO.StreamWriter]::new($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputFile), $false, [Text.UTF8Encoding]::new($false))
$writer.NewLine = "`n"
function Write-Row ([string]$Marker, [uint64]$Id) {
  $writer.Write("$Marker`t$Id")
  $map = $states[$Id]
  $keys = [uint64[]]@($map.Keys)
  [Array]::Sort($keys)
  foreach ($key in $keys) { $writer.Write("`t$key=$($map[$key])") }
  $writer.WriteLine()
}
try {
  $ended = $false
  foreach ($line in [IO.File]::ReadLines((Get-Item -LiteralPath $Trace).FullName)) {
    if ($ended) { throw 'Unexpected data after END.' }
    if ($line -ceq 'END') { $ended = $true; continue }
    $parts = $line.Split("`t")
    $ids = [uint64[]]$parts[1..($parts.Length - 1)]
    $id = $ids[0]
    switch -CaseSensitive ($parts[0]) {
      'N' { $states.Add($id, @{}) }
      'F' { $states.Add($id, $states[$ids[1]].Clone()) }
      'W' { $states[$id][$ids[1]] = $ids[2] }
      'D' { $states[$id].Remove($ids[1]) }
      'M' {
        $children = $ids[1..($ids.Length - 1)]
        $common = $states[$children[0]].Clone()
        foreach ($child in $children) {
          $map = $states[$child]
          if ($null -eq $map) { throw "Unknown source in $line" }
          foreach ($key in @($common.Keys)) {
            if (-not $map.ContainsKey($key) -or $map[$key] -ne $common[$key]) { $common.Remove($key) }
          }
        }
        foreach ($child in $children) { $states.Remove($child) }
        $states[$id] = $common
        Write-Row 'M' $id
      }
      default { throw "Unexpected operation: $line" }
    }
  }
  $remaining = [uint64[]]@($states.Keys)
  [Array]::Sort($remaining)
  foreach ($id in $remaining) { Write-Row 'S' $id }
} finally { $writer.Dispose() }
