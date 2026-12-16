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
$HookPhaseMap = [ordered]@{
  RunnerStarting         = 'runner:starting'
  WorkerStarting         = 'worker:starting'
  BeforeTask             = 'task:before'
  AfterTask              = 'task:after'
  TaskCompleted          = 'task:completed'
  WorkerStopping         = 'worker:stopping'
  BeforeForcedWorkerStop = 'worker:before-forced-stop'
  RunnerStopping         = 'runner:stopping'
}
$HookNames = @(Get-ChildItem -LiteralPath (Join-Path $Owner 'Hooks') -File -Filter '*.ps1' |
    ForEach-Object BaseName | Where-Object { $HookPhaseMap.Contains($_) } | Sort-Object -Unique)
$Registrations = @(foreach ($HookName in $HookNames) {
    $EventName = $HookPhaseMap[$HookName]
    "    `$Context.On('$EventName', { param(`$EventContext) & (Join-Path `$Dir '$HookName.ps1') -Context `$EventContext }.GetNewClosure())"
  }) -join "`r`n"
$Runtime = @"
#Requires -Version 7.6
`$HookDir = Join-Path `$PSScriptRoot 'Hooks'
@{
  Apply = {
    param(`$Context, `$Config)
    `$Dir = `$HookDir
$Registrations
  }.GetNewClosure()
}
"@
[IO.File]::WriteAllText((Join-Path $Owner 'Runtime.ps1'), ($Runtime -replace "`r?`n", "`r`n") + "`r`n")
$Descriptor = @"
@{
  Id                = 'Replay'
  Version           = '0.1.0'
  Description       = 'Offline replay fixture hook owner.'
  License           = 'MIT'
  PowerShellVersion = '7.6'
  Dependencies      = @()
  Modules           = @()
  Runtime           = 'Runtime.ps1'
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
