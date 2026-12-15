#Requires -Version 7.6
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
$ValidHooks = @('RunnerStarting', 'WorkerStarting', 'BeforeTask', 'AfterTask', 'TaskCompleted', 'WorkerStopping', 'BeforeForcedWorkerStop', 'RunnerStopping')
$HookNames = @(Get-ChildItem -LiteralPath (Join-Path $Owner 'Hooks') -File -Filter '*.ps1' |
    ForEach-Object BaseName | Where-Object { $_ -cin $ValidHooks } | Sort-Object -Unique)
$HookLiteral = if ($HookNames.Count) { '@(' + (($HookNames | ForEach-Object { "'$_'" }) -join ', ') + ')' } else { '@()' }
$Descriptor = @"
@{
  Id                = 'Replay'
  Version           = '0.1.0'
  Description       = 'Offline replay fixture hook owner.'
  License           = 'MIT'
  PowerShellVersion = '7.6'
  Dependencies      = @()
  Modules           = @()
  Hooks             = $HookLiteral
}
"@
[IO.File]::WriteAllText((Join-Path $Owner 'Plugin.psd1'), ($Descriptor -replace "`r?`n", "`r`n") + "`r`n")
[IO.File]::WriteAllText((Join-Path $Owner 'README.md'), "# Replay`r`n")
[IO.File]::WriteAllText((Join-Path $Owner 'LICENSE'), "MIT`r`n")
$SelectedPlugins = @($Plugin)
if ($SelectedPlugins -cnotcontains 'Messaging.Core') { $SelectedPlugins += 'Messaging.Core' }
if ($SelectedPlugins -cnotcontains 'Host.StatusReport') { $SelectedPlugins += 'Host.StatusReport' }
$Stage = (& (Join-Path $Tools 'New-DumplingsPluginStage.ps1') -Destination (Join-Path $Modules 'Selected') -Plugin $SelectedPlugins).FullName
& (Join-Path $Tools 'New-DumplingsTestPreset.ps1') -Path (Join-Path $Project 'Runner.yaml') -Store ([ordered]@{ packages = $Stage; fixture = $Modules }) -Plugin ($SelectedPlugins + 'Replay')
