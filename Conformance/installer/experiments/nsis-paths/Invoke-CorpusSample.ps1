#Requires -Version 7.4
# SPDX-License-Identifier: GPL-3.0-or-later
param (
  [Parameter(Mandatory)][string]$Stage,
  [Parameter(Mandatory)][string]$InputPath,
  [Parameter(Mandatory)][string]$OutputPath
)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $Stage 'Plugins/Installer.NSIS.InProcess/Installer.NSIS.InProcess.psd1') -ErrorAction Stop
$InputData = Get-Content -LiteralPath $InputPath -Raw | ConvertFrom-Json -AsHashtable
$Result = Invoke-NSISInstallerCommand -Command Get-NSISInfo -Path $InputData.Path -Options $InputData.Options
if (@($Result).Count -ne 1 -or !$Result.ParserVersionInfo) { throw 'Expected exactly one native NSIS inspection result.' }
$Json = ConvertTo-Json -InputObject $Result -Depth 100 -Compress -WarningAction Stop
$Raw = [IO.File]::Create($OutputPath)
$Zip = [IO.Compression.GZipStream]::new($Raw, [IO.Compression.CompressionLevel]::Fastest)
$Writer = [IO.StreamWriter]::new($Zip)
try { $Writer.Write($Json) }
finally { $Writer.Dispose() }
