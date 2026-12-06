#Requires -Version 7.4
# SPDX-License-Identifier: MIT
param (
  [Parameter(Mandatory)][string]$Project,
  [string[]]$Plugin = @('Task.Package')
)

$ErrorActionPreference = 'Stop'
$Tools = Join-Path $PSScriptRoot '../../Utilities/Testing'
$Modules = Join-Path $Project 'Modules'
$Owner = Join-Path $Modules 'Replay'
if (!(Test-Path -LiteralPath (Join-Path $Owner 'Hooks') -PathType Container)) {
  throw 'Install the replay hooks before creating the runner preset.'
}
[IO.File]::WriteAllText((Join-Path $Owner 'Plugin.psd1'), "@{ Id = 'Replay' }
")
$Stage = (& (Join-Path $Tools 'New-DumplingsPluginStage.ps1') -Destination (Join-Path $Modules 'Selected') -Plugin $Plugin).FullName
& (Join-Path $Tools 'New-DumplingsTestPreset.ps1') -Path (Join-Path $Project 'Runner.yaml') -Store ([ordered]@{ packages = $Stage; fixture = $Modules }) -Plugin ($Plugin + 'Replay')
