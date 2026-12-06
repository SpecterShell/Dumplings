#Requires -Version 7.4
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
Generate a synthetic register-map fork with a large unchanged prefix.
.PARAMETER OutputFile
Destination trace. This is a sensitivity control, not an installer measurement.
.PARAMETER Keys
Number of distinct pre-fork keys.
.PARAMETER Branches
Alternative paths, up to the simulator's 16-path limit.
#>
[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputFile, [ValidateRange(2, 65536)][int]$Keys = 2048, [ValidateRange(2, 16)][int]$Branches = 16)
$writer = [IO.StreamWriter]::new($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputFile), $false, [Text.UTF8Encoding]::new($false))
try {
  $writer.NewLine = "`n"
  for ($key = 0; $key -lt $Keys; $key++) { $writer.WriteLine("W`t0`t$key`t$key") }
  for ($i = 1; $i -le $Branches; $i++) {
    $writer.WriteLine("F`t$i`t0")
    $writer.WriteLine("W`t$i`t$Keys`t$i")
    $writer.WriteLine("D`t$i`t0")
  }
  $writer.WriteLine("M`t0`t" + ((1..$Branches) -join "`t"))
} finally { $writer.Dispose() }
