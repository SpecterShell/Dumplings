#Requires -Version 7.4
# SPDX-License-Identifier: GPL-3.0-or-later
[CmdletBinding()]
param (
  [Parameter(Mandatory)][string]$Stage,
  [Parameter(Mandatory)][string]$CaseDirectory,
  [switch]$Instrumented
)

$ErrorActionPreference = 'Stop'
$Config = Get-Content -LiteralPath (Join-Path $CaseDirectory 'input.json') -Raw | ConvertFrom-Json -AsHashtable
$env:DUMPLINGS_NSIS_CAPTURE_DIRECTORY = if ($Instrumented) { $CaseDirectory }
Import-Module (Join-Path $Stage 'Plugins/Installer.NSIS.InProcess/Installer.NSIS.InProcess.psd1') -ErrorAction Stop
$OutputName = if ($Instrumented) { 'instrumented.json' } else { 'baseline.json' }
$Options = $Config['Options']
$Result = Invoke-NSISInstallerCommand -Command Get-NSISInfo -Path $Config['Path'] -Options $Options
$Json = $Result | ConvertTo-Json -Depth 100 -Compress -WarningAction Stop
[IO.File]::WriteAllText((Join-Path $CaseDirectory $OutputName), $Json + [char]10)
