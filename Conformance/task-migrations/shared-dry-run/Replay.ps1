#Requires -Version 7.6
# SPDX-License-Identifier: MIT

function Update-DryRunReplayDescriptor ([string]$Owner) {
  $hookPhaseMap = [ordered]@{
    RunnerStarting         = 'runner:starting'
    WorkerStarting         = 'worker:starting'
    BeforeTask             = 'task:before'
    AfterTask              = 'task:after'
    TaskCompleted          = 'task:completed'
    WorkerStopping         = 'worker:stopping'
    BeforeForcedWorkerStop = 'worker:before-forced-stop'
    RunnerStopping         = 'runner:stopping'
  }
  $hooksDir = Join-Path $Owner 'Hooks'
  $hookNames = @(if (Test-Path -LiteralPath $hooksDir -PathType Container) {
      Get-ChildItem -LiteralPath $hooksDir -File -Filter '*.ps1' |
        ForEach-Object BaseName | Where-Object { $hookPhaseMap.Contains($_) } | Sort-Object -Unique
    })
  $runtimePath = Join-Path $Owner 'Runtime.ps1'
  $baseRuntimePath = Join-Path $Owner 'DryRunBaseRuntime.ps1'
  $marker = '# dumplings-dryrun-replay-wrapper'
  if ((Test-Path -LiteralPath $runtimePath -PathType Leaf) -and -not (Test-Path -LiteralPath $baseRuntimePath -PathType Leaf)) {
    $existingRuntime = [IO.File]::ReadAllText($runtimePath)
    if ($existingRuntime -notlike "*$marker*") {
      Move-Item -LiteralPath $runtimePath -Destination $baseRuntimePath
    }
  }
  $hasBase = Test-Path -LiteralPath $baseRuntimePath -PathType Leaf
  $registrations = @(foreach ($hookName in $hookNames) {
      $eventName = $hookPhaseMap[$hookName]
      "    `$Context.On('$eventName', { param(`$EventContext) & (Join-Path `$Dir '$hookName.ps1') -Context `$EventContext }.GetNewClosure())"
    }) -join "`r`n"
  $needsSourceCore = $hasBase -and ($hookNames -contains 'BeforeTask') -and
    ((Split-Path -Leaf $Owner) -like 'Source.*') -and
    (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $Owner) 'Source.Core') -PathType Container)
  $requiresBlock = if ($needsSourceCore) {
    if ($hasBase) {
      @"
if (`$null -eq `$Base['Requires']) { `$Base['Requires'] = @{} }
`$Base['Requires']['source.core'] = `$null
"@
    } else {
      "  Requires = @{ 'source.core' = `$null }"
    }
  } else { '' }
  if ($hasBase) {
    $runtimeText = @"
#Requires -Version 7.6
$marker
`$Base = & (Join-Path `$PSScriptRoot 'DryRunBaseRuntime.ps1')
`$BaseApply = `$Base.Apply
`$HookDir = Join-Path `$PSScriptRoot 'Hooks'
$requiresBlock
`$Base.Apply = {
  param(`$Context, `$Config)
  if (`$null -ne `$BaseApply) { & `$BaseApply `$Context `$Config }
  `$Dir = `$HookDir
$registrations
}.GetNewClosure()
`$Base
"@
  } else {
    $runtimeText = @"
#Requires -Version 7.6
$marker
`$HookDir = Join-Path `$PSScriptRoot 'Hooks'
@{
$requiresBlock
  Apply = {
    param(`$Context, `$Config)
    `$Dir = `$HookDir
$registrations
  }.GetNewClosure()
}
"@
  }
  [IO.File]::WriteAllText($runtimePath, ($runtimeText -replace "`r?`n", "`r`n") + "`r`n")

  $descriptorPath = Join-Path $Owner 'Plugin.psd1'
  if (-not (Test-Path -LiteralPath $descriptorPath -PathType Leaf)) {
    $id = Split-Path -Leaf $Owner
    $content = @"
@{
  Id                = '$id'
  Version           = '0.1.0'
  Description       = 'Offline dry-run replay hook owner.'
  License           = 'MIT'
  PowerShellVersion = '7.6'
  Dependencies      = @()
  Modules           = @()
  Runtime           = 'Runtime.ps1'
}
"@
    [IO.File]::WriteAllText($descriptorPath, ($content -replace "`r?`n", "`r`n") + "`r`n")
    [IO.File]::WriteAllText((Join-Path $Owner 'README.md'), "# $id`r`n")
    [IO.File]::WriteAllText((Join-Path $Owner 'LICENSE'), "MIT`r`n")
    return
  }
  $text = [IO.File]::ReadAllText($descriptorPath)
  $text = [regex]::Replace($text, '(?m)^\s*Hooks\s*=\s*@?\([^\)]*\)\r?\n?', '')
  if ($text -notmatch '(?m)^\s*Runtime\s*=') {
    $text = [regex]::Replace($text, '\r?\n\}\s*$', "`r`n  Runtime           = 'Runtime.ps1'`r`n}`r`n")
  }
  [IO.File]::WriteAllText($descriptorPath, $text)
}

function Install-DryRunSourceStartupWrapper ([string]$Owner, [string]$ProviderId, [string]$InjectScript, [string[]]$ExtraFiles = @()) {
  $isCheckout = (Split-Path -Leaf $Owner) -eq 'Z.Replay'
  if ($isCheckout) {
    $bootstrapDir = [IO.Directory]::CreateDirectory((Join-Path (Split-Path -Parent $Owner) 'A.ReplayBootstrap')).FullName
    Copy-Item -LiteralPath $InjectScript -Destination (Join-Path $bootstrapDir 'InjectRunnerStarting.ps1') -Force
    foreach ($extra in $ExtraFiles) {
      Copy-Item -LiteralPath $extra -Destination $bootstrapDir -Force
    }
    $wrapper = @'
#Requires -Version 7.6
$HookDir = $PSScriptRoot
@{
  Apply = {
    param($Context, $Config)
    $Dir = $HookDir
    $Context.On('providers:register', {
      param($EventContext)
      & (Join-Path $Dir 'InjectRunnerStarting.ps1') -Context $EventContext
    }.GetNewClosure())
  }.GetNewClosure()
}
'@
    [IO.File]::WriteAllText((Join-Path $bootstrapDir 'Runtime.ps1'), ($wrapper -replace "`r?`n", "`r`n") + "`r`n")
    $desc = @"
@{
  Id                = 'A.ReplayBootstrap'
  Version           = '0.1.0'
  Description       = 'Offline dry-run replay provider bootstrap.'
  License           = 'MIT'
  PowerShellVersion = '7.6'
  Dependencies      = @()
  Modules           = @()
  Runtime           = 'Runtime.ps1'
}
"@
    [IO.File]::WriteAllText((Join-Path $bootstrapDir 'Plugin.psd1'), ($desc -replace "`r?`n", "`r`n") + "`r`n")
    [IO.File]::WriteAllText((Join-Path $bootstrapDir 'README.md'), "# A.ReplayBootstrap`r`n")
    [IO.File]::WriteAllText((Join-Path $bootstrapDir 'LICENSE'), "MIT`r`n")
    return
  }

  $targetDir = Join-Path (Split-Path -Parent $Owner) $ProviderId
  Copy-Item -LiteralPath $InjectScript -Destination (Join-Path $targetDir 'InjectRunnerStarting.ps1') -Force
  foreach ($extra in $ExtraFiles) {
    Copy-Item -LiteralPath $extra -Destination $targetDir -Force
  }
  $runtimePath = Join-Path $targetDir 'Runtime.ps1'
  $origPath = Join-Path $targetDir 'OriginalRuntime.ps1'
  if ((Test-Path -LiteralPath $runtimePath -PathType Leaf) -and -not (Test-Path -LiteralPath $origPath -PathType Leaf)) {
    Move-Item -LiteralPath $runtimePath -Destination $origPath
  }
  if (Test-Path -LiteralPath $origPath -PathType Leaf) {
    $wrapper = @'
#Requires -Version 7.6
$Orig = & (Join-Path $PSScriptRoot 'OriginalRuntime.ps1')
$OrigApply = $Orig.Apply
$HookDir = $PSScriptRoot
$Orig.Apply = {
  param($Context, $Config)
  $Dir = $HookDir
  $Context.On('providers:register', {
    param($EventContext)
    & (Join-Path $Dir 'InjectRunnerStarting.ps1') -Context $EventContext
  }.GetNewClosure())
  if ($null -ne $OrigApply) { & $OrigApply $Context $Config }
}.GetNewClosure()
$Orig
'@
  } else {
    $wrapper = @'
#Requires -Version 7.6
$HookDir = $PSScriptRoot
@{
  Apply = {
    param($Context, $Config)
    $Dir = $HookDir
    $Context.On('providers:register', {
      param($EventContext)
      & (Join-Path $Dir 'InjectRunnerStarting.ps1') -Context $EventContext
    }.GetNewClosure())
  }.GetNewClosure()
}
'@
  }
  [IO.File]::WriteAllText($runtimePath, ($wrapper -replace "`r?`n", "`r`n") + "`r`n")
}

function Add-DryRunReplayHooks ($Replay, [string]$Owner) {
  $directory = [IO.Directory]::CreateDirectory((Join-Path $Owner 'Hooks')).FullName
  foreach ($source in "$PSScriptRoot/WorkerStarting.ps1", "$PSScriptRoot/AfterTask.ps1", "$($Replay.CasePath)/Configure.ps1") {
    $destination = Join-Path $directory (Split-Path -Leaf $source)
    if (Test-Path -LiteralPath $destination) { throw "Replay would replace a production hook: $destination" }
    Copy-Item -LiteralPath $source -Destination $destination
  }
  Update-DryRunReplayDescriptor $Owner
}

function New-DryRunReplay ([string]$Root, [string]$CasePath, [string]$ReferencePath, [string]$HookOwner, [string[]]$Plugin = @()) {
  Import-Module powershell-yaml -ErrorAction Stop
  $repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
  $basePlugins = @('Task.Package', 'WinGet.Repository.Local', 'Host.StatusReport', 'Messaging.Core')
  $selectedPlugins = @($basePlugins + $Plugin)
  if ($HookOwner -and $selectedPlugins -cnotcontains $HookOwner) { $selectedPlugins += $HookOwner }
  if (@($selectedPlugins | Where-Object { $_ -like 'Source.*' }).Count -gt 0 -and $selectedPlugins -cnotcontains 'Source.Core') {
    $selectedPlugins += 'Source.Core'
  }
  $built = (& "$repo/Utilities/Testing/New-DumplingsPluginStage.ps1" -Plugin $selectedPlugins -Destination "$Root/assembled").FullName
  $replay = @{
    Root = $Root; Repository = $repo; CasePath = $CasePath
    Stage = Join-Path $Root 'relocated stage'; Plugins = $selectedPlugins
    Reference = Join-Path $Root 'reference'
  }
  [IO.Directory]::Move($built, $replay.Stage)
  Copy-Item -LiteralPath $ReferencePath -Destination $replay.Reference -Recurse
  Add-DryRunReplayHooks $replay (Join-Path $replay.Stage "Plugins/$HookOwner")
  $replay
}

function Invoke-DryRunLayout ($Replay, [string]$Mode, [string]$Project, [hashtable]$Fixture, [string]$TaskSource) {
  $name = $Fixture.task
  $repo = $Replay.Repository
  $task = [IO.Directory]::CreateDirectory((Join-Path $Project "Tasks/$name")).FullName
  if (!$TaskSource) { $TaskSource = "$repo/Tasks/$name" }
  Copy-Item -LiteralPath "$TaskSource/Script.ps1", "$TaskSource/Config.yaml" -Destination $task
  $state = Join-Path $task 'Log_1.yaml'
  @{ StateFormat = 2; State = $Fixture.prior } | ConvertTo-Yaml -OutFile $state
  $initialState = (Get-FileHash -LiteralPath $state).Hash
  $Fixture | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath "$Project/fixture.json"
  $pages = Join-Path $Replay.CasePath 'pages'
  if (Test-Path -LiteralPath $pages -PathType Container) { Copy-Item -LiteralPath $pages -Destination $Project -Recurse }
  $store = if ($Mode -eq 'checkout') { "$repo/Modules/Dumplings.Plugins" } else { $Replay.Stage }
  $moduleRoot = Join-Path $store 'Plugins'
  @{
    ReplayMode = $Mode; Dry = $true; EnableWrite = $false; EnableMessage = $false; EnableSubmit = $true; NoSkip = $true
    ReplayModuleRoot = $moduleRoot
    SkipInstallerAnalysis = $true; WinGetOriginRepoOwner = 'offline'; LocalRepoPath = $Replay.Reference; Timeout = 90
  } | ConvertTo-Yaml -OutFile "$Project/Preference.yaml"
  $stores = [ordered]@{ package = $store }
  $plugins = $Replay.Plugins
  if ($Mode -eq 'checkout') {
    $fixtureStore = Join-Path $Project 'Modules'
    $owner = Join-Path $fixtureStore 'Z.Replay'
    Add-DryRunReplayHooks $Replay $owner
    $stores.Add('fixture', $fixtureStore)
    $fixturePlugins = @('Z.Replay')
    if (Test-Path -LiteralPath (Join-Path $fixtureStore 'A.ReplayBootstrap') -PathType Container) {
      $fixturePlugins = @('A.ReplayBootstrap') + $fixturePlugins
    }
    $plugins = $fixturePlugins + @($plugins)
  } else {
    $trap = [IO.Directory]::CreateDirectory((Join-Path $Project 'Modules/Forbidden')).FullName
    Set-Content -LiteralPath "$trap/Index.ps1" -Value 'throw "The staged replay entered the checkout loader."'
  }
  $writerStore = Join-Path $Project 'WriterStore'
  $writerDir = [IO.Directory]::CreateDirectory((Join-Path $writerStore 'OfflineWriter')).FullName
  $writerRuntime = @'
#Requires -Version 7.6
@{
  Provides = @('winget.repository.write')
  Requires = @{ read = @{ Capability = 'winget.repository.read' } }
  Apply = {
    param($Context, $Config)
    $Reader = $Context.Services['read']
    $Desc = @{ Kind = 'GitHub'; Owner = 'offline'; Repository = 'winget-pkgs'; RepositoryId = 1; ManifestPath = 'manifests' }
    $Writer = [pscustomobject]@{}
    $Writer | Add-Member -MemberType ScriptMethod -Name GetDescriptor -Value { $Desc.Clone() }.GetNewClosure() -Force
    $Writer | Add-Member -MemberType ScriptMethod -Name GetIdentity -Value { $Desc.Clone() }.GetNewClosure() -Force
    $Writer | Add-Member -MemberType ScriptMethod -Name GetHead -Value { param($Ref) @{ Sha = '1' * 40; TreeSha = '2' * 40 } } -Force
    $Writer | Add-Member -MemberType ScriptMethod -Name ReadManifestsAt -Value { param($Id, $Ver, $Rev) $Reader.ReadManifests($Id, $Ver) }.GetNewClosure() -Force
    $Writer | Add-Member -MemberType ScriptMethod -Name GetVersionsAt -Value { param($Id, $Rev) $Reader.GetVersions($Id) }.GetNewClosure() -Force
    $Writer | Add-Member -MemberType ScriptMethod -Name ReadVersionFiles -Value {
      param($Id, $Ver, $Rev)
      $Res = $Reader.ReadManifests($Id, $Ver)
      if ($Res.Status -cne 'Found') { return [string[]]@() }
      $Leaf = Get-WinGetGitHubPackagePath -PackageIdentifier $Id -PackageVersion $Ver -RootPath 'manifests'
      $Paths = [Collections.Generic.List[string]]::new()
      $Paths.Add("$Leaf/$Id.yaml")
      if ($Res.Documents.Installer) { $Paths.Add("$Leaf/$Id.installer.yaml") }
      foreach ($Loc in $Res.Documents.Locale.get_Keys()) { $Paths.Add("$Leaf/$Id.locale.$Loc.yaml") }
      return [string[]]$Paths.ToArray()
    }.GetNewClosure() -Force
    $Context.Provide('winget.repository.write', $Writer)
  }
}
'@
  [IO.File]::WriteAllText((Join-Path $writerDir 'Runtime.ps1'), ($writerRuntime -replace "`r?`n", "`r`n") + "`r`n")
  $writerDesc = @'
@{
  Id                = 'OfflineWriter'
  Version           = '0.1.0'
  Description       = 'Offline dry-run replay fake repository writer.'
  License           = 'MIT'
  PowerShellVersion = '7.6'
  Dependencies      = @()
  Modules           = @()
  Runtime           = 'Runtime.ps1'
}
'@
  [IO.File]::WriteAllText((Join-Path $writerDir 'Plugin.psd1'), ($writerDesc -replace "`r?`n", "`r`n") + "`r`n")
  [IO.File]::WriteAllText((Join-Path $writerDir 'README.md'), "# OfflineWriter`r`n")
  [IO.File]::WriteAllText((Join-Path $writerDir 'LICENSE'), "MIT`r`n")
  $stores.Add('writer', $writerStore)
  $rows = [Collections.Generic.List[Collections.IDictionary]]::new()
  foreach ($pluginName in $plugins) {
    if ($pluginName -cin 'Task.Package', 'WinGet.Repository.Local', 'WinGet.Publication') { continue }
    $rows.Add([ordered]@{ name = $pluginName })
  }
  $rows.Add([ordered]@{
      id     = 'offline-reference-repo'
      name   = 'WinGet.Repository.Local'
      config = [ordered]@{ Path = $Replay.Reference; ManifestPath = 'manifests' }
    })
  $rows.Add([ordered]@{
      id   = 'OfflineWriter'
      name = 'OfflineWriter'
      bind = [ordered]@{ read = 'offline-reference-repo' }
    })
  $rows.Add([ordered]@{
      id     = 'offline-pub'
      name   = 'WinGet.Publication'
      config = [ordered]@{ Mode = 'Commit'; Branch = 'master' }
      bind   = [ordered]@{ read = 'offline-reference-repo'; write = 'OfflineWriter' }
    })
  $rows.Add([ordered]@{
      id   = 'Task.Package'
      name = 'Task.Package'
      bind = [ordered]@{ publish = @('offline-pub') }
    })
  $preset = & "$repo/Utilities/Testing/New-DumplingsTestPreset.ps1" -Path "$Project/Runner.yaml" -Store $stores -Row $rows.ToArray()

  $log = Join-Path $Project 'runner.log'
  & (Join-Path $PSHOME 'pwsh.exe') -NoProfile -NonInteractive -WorkingDirectory $Project -Command {
    param ($Runner, $Preset, $TaskName)
    $ErrorActionPreference = 'Stop'
    foreach ($name in 'DUMPLINGS_SECRET', 'GH_DUMPLINGS_TOKEN', 'GH_TOKEN', 'GITHUB_TOKEN', 'TG_BOT_TOKEN', 'TG_CHAT_ID', 'MT_BOT_TOKEN', 'MT_ROOM_ID', 'NO_PROXY') {
      Remove-Item -LiteralPath "Env:$name" -ErrorAction Ignore
    }
    $env:HTTP_PROXY = $env:HTTPS_PROXY = $env:ALL_PROXY = 'http://127.0.0.1:1'
    function global:Install-Module { throw 'Offline replay cannot install prerequisites.' }
    $arguments = @{ Name = $TaskName; ThrottleLimit = 1; PassThru = $true; PresetPath = $Preset }
    $tasks = @(& $Runner @arguments)
    if ($tasks.Count -ne 1 -or $tasks[0].Name -cne $TaskName -or !$tasks[0].InvocationSucceeded -or $tasks[0].InvocationSkipped) {
      throw "Core did not return one successful task for $TaskName."
    }
    if (Test-Path -LiteralPath $Global:DumplingsCache) { throw 'Core left its installer cache behind.' }
  } -args "$repo/Core/Index.ps1", $preset, $name *> $log
  $LASTEXITCODE | Should -Be 0 -Because (Get-Content -LiteralPath $log -Raw)
  (Get-FileHash -LiteralPath $state).Hash | Should -BeExactly $initialState
  @(Get-ChildItem -LiteralPath $task -Filter 'Log_*.yaml' -File) | Should -HaveCount 1
  $report = Get-Content -LiteralPath "$Project/Outputs/Status/status.json" -Raw | ConvertFrom-Json
  $report.stopReason | Should -BeExactly 'Completed'
  $report.summary.succeeded | Should -Be 1
  $report.tasks[0].state | Should -BeExactly 'Succeeded'
  $report.tasks[0].name | Should -BeExactly $name
  $report.tasks[0].error | Should -BeNullOrEmpty
  return , ([Text.Json.Nodes.JsonNode]::Parse([IO.File]::ReadAllText("$Project/observed.json")))
}

function Invoke-DryRunParity ($Replay, [string]$CaseId, [hashtable]$Fixture) {
  $checkout = Join-Path $Replay.Root "checkout-$CaseId"
  $staged = Join-Path $Replay.Root "staged-$CaseId"
  $before = Invoke-DryRunLayout $Replay checkout $checkout $Fixture
  $after = Invoke-DryRunLayout $Replay staged $staged $Fixture
  if (![Text.Json.Nodes.JsonNode]::DeepEquals($before, $after)) {
    $fields = $before.AsObject().GetEnumerator() | Where-Object { ![Text.Json.Nodes.JsonNode]::DeepEquals($_.Value, $after[$_.Key]) } | ForEach-Object Key
    throw "$CaseId observations differ: $($fields -join ', ')"
  }
  @{ Checkout = $checkout; Staged = $staged; Observed = $after.ToJsonString() | ConvertFrom-Json }
}

function Assert-DryRunManifestParity ($Run, [string[]]$RelativePaths = @()) {
  foreach ($project in $Run.Checkout, $Run.Staged) {
    $root = Join-Path $project 'Outputs/WinGet'
    $actual = @(if (Test-Path -LiteralPath $root) {
        Get-ChildItem -LiteralPath $root -Recurse -File |
          ForEach-Object { [IO.Path]::GetRelativePath($root, $_.FullName).Replace('\', '/') } | Sort-Object
      })
    ($actual -join '|') | Should -BeExactly (($RelativePaths | Sort-Object) -join '|')
  }
  foreach ($file in $RelativePaths) {
    $path = "Outputs/WinGet/$file"
    [Linq.Enumerable]::SequenceEqual[byte]([IO.File]::ReadAllBytes((Join-Path $Run.Checkout $path)), [IO.File]::ReadAllBytes((Join-Path $Run.Staged $path))) |
      Should -BeTrue -Because "$path must match byte for byte"
  }
}
