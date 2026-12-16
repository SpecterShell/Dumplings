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
  Provides = @('winget.repository.write')
  Requires = @{ read = @{ Capability = 'winget.repository.read' } }
  Apply = {
    param(`$Context, `$Config)
    `$Dir = `$HookDir
    `$Reader = `$Context.Services['read']
    `$Desc = @{ Kind = 'GitHub'; Owner = 'offline'; Repository = 'winget-pkgs'; RepositoryId = 1; ManifestPath = 'manifests' }
    `$Writer = [pscustomobject]@{}
    `$Writer | Add-Member -MemberType ScriptMethod -Name GetDescriptor -Value { `$Desc.Clone() }.GetNewClosure() -Force
    `$Writer | Add-Member -MemberType ScriptMethod -Name GetIdentity -Value { `$Desc.Clone() }.GetNewClosure() -Force
    `$Writer | Add-Member -MemberType ScriptMethod -Name GetHead -Value { param(`$Ref) @{ Sha = '1' * 40; TreeSha = '2' * 40 } } -Force
    `$Writer | Add-Member -MemberType ScriptMethod -Name ReadManifestsAt -Value { param(`$Id, `$Ver, `$Rev) `$Reader.ReadManifests(`$Id, `$Ver) }.GetNewClosure() -Force
    `$Writer | Add-Member -MemberType ScriptMethod -Name GetVersionsAt -Value { param(`$Id, `$Rev) `$Reader.GetVersions(`$Id) }.GetNewClosure() -Force
    `$Writer | Add-Member -MemberType ScriptMethod -Name ReadVersionFiles -Value {
      param(`$Id, `$Ver, `$Rev)
      `$Res = `$Reader.ReadManifests(`$Id, `$Ver)
      if (`$Res.Status -cne 'Found') { return [string[]]@() }
      `$Leaf = Get-WinGetGitHubPackagePath -PackageIdentifier `$Id -PackageVersion `$Ver -RootPath 'manifests'
      `$Paths = [Collections.Generic.List[string]]::new()
      `$Paths.Add("`$Leaf/`$Id.yaml")
      if (`$Res.Documents.Installer) { `$Paths.Add("`$Leaf/`$Id.installer.yaml") }
      foreach (`$Loc in `$Res.Documents.Locale.get_Keys()) { `$Paths.Add("`$Leaf/`$Id.locale.`$Loc.yaml") }
      return [string[]]`$Paths.ToArray()
    }.GetNewClosure() -Force
    `$Context.Provide('winget.repository.write', `$Writer)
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
$NeedsOfflinePub = ($SelectedPlugins -ccontains 'Task.Package')
if ($NeedsOfflinePub) {
  if ($SelectedPlugins -cnotcontains 'WinGet.Repository.Local') { $SelectedPlugins += 'WinGet.Repository.Local' }
  if ($SelectedPlugins -cnotcontains 'WinGet.Publication') { $SelectedPlugins += 'WinGet.Publication' }
}
$Stage = (& (Join-Path $Tools 'New-DumplingsPluginStage.ps1') -Destination (Join-Path $Modules 'Selected') -Plugin $SelectedPlugins).FullName
if ($NeedsOfflinePub) {
  $Rows = [Collections.Generic.List[Collections.IDictionary]]::new()
  foreach ($Name in $SelectedPlugins) {
    if ($Name -cin 'Task.Package', 'WinGet.Repository.Local', 'WinGet.Publication') { continue }
    $Rows.Add([ordered]@{ name = $Name })
  }
  $Rows.Add([ordered]@{
      id     = 'offline-reference-repo'
      name   = 'WinGet.Repository.Local'
      config = [ordered]@{ Path = 'reference'; ManifestPath = 'manifests' }
    })
  $Rows.Add([ordered]@{
      id   = 'Replay'
      name = 'Replay'
      bind = [ordered]@{ read = 'offline-reference-repo' }
    })
  $Rows.Add([ordered]@{
      id     = 'offline-pub'
      name   = 'WinGet.Publication'
      config = [ordered]@{ Mode = 'Commit'; Branch = 'master' }
      bind   = [ordered]@{ read = 'offline-reference-repo'; write = 'Replay' }
    })
  $Rows.Add([ordered]@{
      id   = 'Task.Package'
      name = 'Task.Package'
      bind = [ordered]@{ publish = @('offline-pub') }
    })
  & (Join-Path $Tools 'New-DumplingsTestPreset.ps1') -Path (Join-Path $Project 'Runner.yaml') -Store ([ordered]@{ packages = $Stage; fixture = $Modules }) -Row $Rows.ToArray()
} else {
  & (Join-Path $Tools 'New-DumplingsTestPreset.ps1') -Path (Join-Path $Project 'Runner.yaml') -Store ([ordered]@{ packages = $Stage; fixture = $Modules }) -Plugin ($SelectedPlugins + 'Replay')
}
