#Requires -Version 7.6
# SPDX-License-Identifier: MIT
[CmdletBinding()]
param(
  [string]$OutputDirectory,
  [ValidateSet('Checkout', 'Staged')][string]$Layout = 'Checkout',
  [ValidateSet('SimpleTask', 'PackageTask')][string]$TaskType = 'SimpleTask',
  [ValidateRange(4, 20000)][int]$TaskCount = 4200,
  [ValidateRange(1, 32)][int]$Workers = 2,
  [ValidateRange(1, 20000)][int]$SampleEvery = 350,
  [ValidateRange(0, 65536)][int]$PayloadBytes = 32768,
  [ValidateRange(30, 7200)][int]$TimeoutSeconds = 600,
  [switch]$CollectAfterRun,
  [string]$HeapInspector
)

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
if ($TaskCount -lt $Workers) { throw 'Task count must be at least the worker count.' }
if ($TaskType -eq 'PackageTask' -and $Layout -ne 'Checkout') { throw 'PackageTask coverage requires the checkout layout.' }
if (!$OutputDirectory) {
  $OutputDirectory = Join-Path $repo ('Sandbox/Evidence/task-memory/' + [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ'))
}
$root = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory)
$scratch = Join-Path $repo 'Sandbox'
$relative = [IO.Path]::GetRelativePath($scratch, $root)
if ([IO.Path]::IsPathRooted($relative) -or ($relative -split '[\\/]')[0] -in '.', '..') {
  throw 'OutputDirectory must be a new path under the repository Sandbox.'
}
if (Test-Path -LiteralPath $root) { throw "Evidence directory already exists: $root" }
if ($HeapInspector) { $HeapInspector = (Resolve-Path -LiteralPath $HeapInspector).Path }
$requiredModules = if ($Layout -eq 'Checkout') { 'powershell-yaml', 'PowerHTML' } else { 'powershell-yaml' }
foreach ($module in $requiredModules) {
  if (!(Get-Module -Name $module -ListAvailable)) { throw "Install $module before running the offline soak." }
}
$null = [IO.Directory]::CreateDirectory($root)
"Evidence: $root"

$core = [IO.Directory]::CreateDirectory((Join-Path $root 'Core')).FullName
foreach ($name in 'Index.ps1', 'Worker.ps1', 'Assets', 'Libraries') {
  Copy-Item -LiteralPath (Join-Path $repo "Core/$name") -Destination $core -Recurse
}
if ($Layout -eq 'Staged') {
  $moduleRoot = (& (Join-Path $repo 'Utilities/Testing/New-DumplingsPluginStage.ps1') -Plugin Task.Simple -Destination (Join-Path $root 'Stage')).FullName
} else {
  $moduleRoot = [IO.Directory]::CreateDirectory((Join-Path $root 'Modules/Dumplings.Plugins')).FullName
  Copy-Item -LiteralPath (Join-Path $repo 'Modules/Dumplings.Plugins/Plugins') -Destination $moduleRoot -Recurse
}
$provider = ($TaskType -eq 'PackageTask') ? 'Task.Package' : 'Task.Simple'
$probeRoot = Join-Path $root 'ProbeStore'
$probePath = Join-Path $probeRoot 'Plugins/Probe.TaskMemory'
$hooks = [IO.Directory]::CreateDirectory((Join-Path $probePath 'Hooks')).FullName
$definitions = [ordered]@{
  RunnerStarting = @'
param($Context)
if ($Context.TaskStates.Count -ne ((Get-Content -LiteralPath (Join-Path $Context.RootPath 'settings.json') -Raw | ConvertFrom-Json).Tasks)) {
  throw 'The scheduler did not plan every generated task.'
}
[Dumplings.TaskMemory.Probe]::Record('planned')
'@
  WorkerStarting = @'
param($Context)
[Dumplings.TaskMemory.Probe]::StartWorker($Context.WorkerId, [runspace]::DefaultRunspace.InstanceId)
'@
  BeforeTask     = @'
param($Context)
$Context.Scope.Own([Dumplings.TaskMemory.Probe]::StartTask($Context.Task))
'@
  TaskCompleted  = @'
param($Context)
if ($Context.Task.Type -eq 'PackageTask' -and !$Context.Task.ArtifactOwner.IsDisposed) {
  throw 'Core did not dispose the package artifact owner before completion.'
}
[Dumplings.TaskMemory.Probe]::CompleteTask([int]$Context.TaskName.Substring(4), $Context.WorkerId, $Context.Outcome, [string]$Context.InvocationError)
'@
  WorkerStopping = @'
param($Context)
[Dumplings.TaskMemory.Probe]::Record("worker-stop-$($Context.WorkerId)")
'@
  RunnerStopping = @'
param($Context)
[Dumplings.TaskMemory.Probe]::Record('runner-stopping')
$result = @{
  StopReason = $Context.StopReason
  Planned = $Context.TaskStates.Count
  Succeeded = @($Context.TaskStates.Values.Where({ $_ -ceq 'Succeeded' })).Count
  RemainingJobs = $Context.RunningJobs.Count
  SharedStorageKeys = $Context.Storage.Count
}
$result | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $Context.RootPath 'scheduler.json')
'@
}
[IO.File]::WriteAllText((Join-Path $probePath 'Plugin.psd1'), @"
@{
  Id = 'Probe.TaskMemory'
  Version = '0.1.0'
  Description = 'Observe task lifetime and scheduler teardown.'
  License = 'MIT'
  PowerShellVersion = '7.6'
  Dependencies = @('$provider')
  Modules = @()
  Runtime = 'Runtime.ps1'
}
"@ + [Environment]::NewLine)
foreach ($hook in $definitions.GetEnumerator()) { [IO.File]::WriteAllText((Join-Path $hooks "$($hook.Key).ps1"), $hook.Value) }
[IO.File]::WriteAllText((Join-Path $probePath 'Runtime.ps1'), @'
#Requires -Version 7.6
$HookDir = Join-Path $PSScriptRoot 'Hooks'
@{
  Apply = {
    param($Context)
    $Dir = $HookDir
    $Context.On('runner:starting', { param($EventContext) & (Join-Path $Dir 'RunnerStarting.ps1') -Context $EventContext }.GetNewClosure())
    $Context.On('worker:starting', { param($EventContext) & (Join-Path $Dir 'WorkerStarting.ps1') -Context $EventContext }.GetNewClosure())
    $Context.On('task:before', { param($EventContext) & (Join-Path $Dir 'BeforeTask.ps1') -Context $EventContext }.GetNewClosure())
    $Context.On('task:completed', { param($EventContext) & (Join-Path $Dir 'TaskCompleted.ps1') -Context $EventContext }.GetNewClosure())
    $Context.On('worker:stopping', { param($EventContext) & (Join-Path $Dir 'WorkerStopping.ps1') -Context $EventContext }.GetNewClosure())
    $Context.On('runner:stopping', { param($EventContext) & (Join-Path $Dir 'RunnerStopping.ps1') -Context $EventContext }.GetNewClosure())
  }.GetNewClosure()
}
'@ + [Environment]::NewLine)
Copy-Item -LiteralPath (Join-Path $repo 'LICENSE'), (Join-Path $PSScriptRoot 'README.md') -Destination $probePath
$plugins = @($provider, 'Probe.TaskMemory')
if ($Layout -eq 'Checkout') { $plugins += @('Host.StatusReport', 'Messaging.Core') }
$stores = [ordered]@{ plugins = $moduleRoot; probe = $probeRoot }
$null = & (Join-Path $PSScriptRoot '../New-DumplingsTestPreset.ps1') -Path (Join-Path $root 'Runner.yaml') -Store $stores -Plugin $plugins
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Probe.cs') -Destination $root
[IO.File]::WriteAllText((Join-Path $root 'fixture.json'), '{"Version":"2.4.1","Config":{"Stable":true,"Channel":"test"},"Builds":[{"Architecture":"x64","Size":32},{"Architecture":"x86","Size":24},{"Architecture":"arm64","Size":48}]}')
$preference = "Dry: true`nEnableWrite: false`nEnableMessage: false`nEnableSubmit: false`nTimeout: $TimeoutSeconds`n"
if ($Layout -eq 'Checkout') { $preference += "PowerShellModules: [PowerHTML, powershell-yaml]`n" }
[IO.File]::WriteAllText((Join-Path $root 'Preference.yaml'), $preference)
@{
  Layout = $Layout; TaskType = $TaskType; Tasks = $TaskCount; Workers = $Workers; SampleEvery = $SampleEvery; PayloadBytes = $PayloadBytes
  Diagnostic = [bool]$HeapInspector; CollectAfterRun = [bool]$CollectAfterRun -or [bool]$HeapInspector
  TimeoutSeconds = $TimeoutSeconds; PowerShell = $PSVersionTable.PSVersion.ToString()
  LogicalProcessors = [Environment]::ProcessorCount; CoreHead = (git -C (Join-Path $repo 'Core') rev-parse HEAD)
} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $root 'settings.json')
$sources = $core, $moduleRoot, $probeRoot, (Join-Path $root 'Runner.yaml'), (Join-Path $root 'Probe.cs')
Get-ChildItem -LiteralPath $sources -Recurse -File | Sort-Object FullName | ForEach-Object {
  @{ Path = [IO.Path]::GetRelativePath($root, $_.FullName).Replace('\', '/'); Sha256 = (Get-FileHash -LiteralPath $_.FullName).Hash }
} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $root 'source-sha256.json')
$body = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Task.ps1'))
for ($i = 1; $i -le $TaskCount; $i++) {
  $task = [IO.Directory]::CreateDirectory((Join-Path $root ('Tasks/Task{0:d5}' -f $i))).FullName
  $config = "Type: $TaskType`nSequence: $i`n"
  if ($TaskType -eq 'PackageTask') {
    $config += "CheckVersionOnly: true`n"
    [IO.File]::WriteAllText((Join-Path $task 'State.yaml'), "Version: '2.4.1'`nInstaller: []`nLocale: []`n")
  }
  if ($i % 4 -ne 1) { $config += ('DependsOn: Task{0:d5}' -f ($i - 1)) + "`n" }
  [IO.File]::WriteAllText((Join-Path $task 'Config.yaml'), $config)
  [IO.File]::WriteAllText((Join-Path $task 'Script.ps1'), $body)
}

$pwsh = (Get-Process -Id $PID).MainModule.FileName
$start = [Diagnostics.ProcessStartInfo]::new($pwsh)
$start.UseShellExecute = $false
$start.CreateNoWindow = $true
$start.WorkingDirectory = $root
$start.RedirectStandardOutput = $start.RedirectStandardError = $true
$tempRoot = [IO.Directory]::CreateDirectory((Join-Path $root 'tmp')).FullName
$start.Environment['TEMP'] = $tempRoot
$start.Environment['TMP'] = $tempRoot
foreach ($name in 'DUMPLINGS_SECRET', 'GH_DUMPLINGS_TOKEN', 'GH_TOKEN', 'GITHUB_TOKEN', 'TG_BOT_TOKEN', 'TG_CHAT_ID', 'MT_BOT_TOKEN', 'MT_ROOM_ID', 'NO_PROXY') {
  $null = $start.Environment.Remove($name)
}
foreach ($name in 'HTTP_PROXY', 'HTTPS_PROXY', 'ALL_PROXY') { $start.Environment[$name] = 'http://127.0.0.1:1' }
foreach ($argument in '-NoProfile', '-NonInteractive', '-File', (Join-Path $PSScriptRoot 'Invoke-Runner.ps1'), '-Project', $root) {
  $start.ArgumentList.Add($argument)
}
$process = [Diagnostics.Process]::Start($start)
$log = [IO.File]::Create((Join-Path $root 'runner.stdout'))
$err = [IO.File]::Create((Join-Path $root 'runner.stderr'))
$stdout = $process.StandardOutput.BaseStream.CopyToAsync($log)
$stderr = $process.StandardError.BaseStream.CopyToAsync($err)
$clock = [Diagnostics.Stopwatch]::StartNew()
try {
  if ($HeapInspector) {
    $midpoint = [int][Math]::Floor($TaskCount / 2)
    foreach ($phase in 'planned', "batch-$midpoint", "batch-$TaskCount", 'runner-stopping', 'post-gc') {
      $ready = Join-Path $root "$phase.ready"
      while (!(Test-Path -LiteralPath $ready) -and !$process.HasExited -and $clock.Elapsed.TotalSeconds -lt $TimeoutSeconds) { Start-Sleep -Milliseconds 100 }
      if (!(Test-Path -LiteralPath $ready)) { throw "Missing heap checkpoint: $phase" }
      try {
        & dotnet $HeapInspector $process.Id (Join-Path $PSHOME 'mscordaccore.dll') (Join-Path $root "$phase-heap.json")
        if ($LASTEXITCODE) { throw "Heap inspector failed at $phase." }
      } finally { [IO.File]::WriteAllText((Join-Path $root "$phase.release"), '') }
    }
  }
  $remaining = [Math]::Max(0, $TimeoutSeconds * 1000 - [int]$clock.ElapsedMilliseconds)
  if (!$process.WaitForExit($remaining) -or $process.ExitCode) { throw "Soak runner failed; see $root/runner.stderr" }
} finally {
  if (!$process.HasExited) { $process.Kill($true); $process.WaitForExit() }
  $null = $stdout.GetAwaiter().GetResult()
  $null = $stderr.GetAwaiter().GetResult()
  $log.Dispose()
  $err.Dispose()
  $process.Dispose()
}
$scheduler = Get-Content -LiteralPath (Join-Path $root 'scheduler.json') -Raw | ConvertFrom-Json
if ($scheduler.StopReason -cne 'Completed' -or $scheduler.Planned -ne $TaskCount -or $scheduler.Succeeded -ne $TaskCount -or
  $scheduler.RemainingJobs -ne 0) { throw 'Incomplete or invalid runner measurements.' }
if ($Layout -eq 'Checkout') {
  $status = Get-Content -LiteralPath (Join-Path $root 'Outputs/Status/status.json') -Raw | ConvertFrom-Json
  if ($status.summary.succeeded -ne $TaskCount -or $status.tasks.Count -ne $TaskCount) {
    throw 'The checkout status report did not account for all tasks.'
  }
}
$samples = @(Get-Content -LiteralPath (Join-Path $root 'samples.jsonl') | ConvertFrom-Json)
$afterRun = $samples | Where-Object Phase -CEQ 'after-run'
$postGc = $samples | Where-Object Phase -CEQ 'post-gc'
if (!$afterRun -or (($CollectAfterRun -or $HeapInspector) -and (!$postGc -or $postGc.Gen2 -le $afterRun.Gen2))) {
  throw 'Missing or invalid shutdown memory checkpoint.'
}
[pscustomobject]@{
  Evidence = $root; Layout = $Layout; TaskType = $TaskType; WallMs = $clock.ElapsedMilliseconds; Tasks = $TaskCount; Workers = $Workers
  PeakWorkingSet          = ($samples.PeakWorkingSet | Measure-Object -Maximum).Maximum
  PeakSampledPrivateBytes = ($samples.PrivateBytes | Measure-Object -Maximum).Maximum
  WorkerTaskCounts        = $samples[-1].WorkerTaskCounts
  PostRunManagedEstimate  = $afterRun.ManagedEstimate
  PostGcManagedEstimate   = $postGc.ManagedEstimate
} | Tee-Object -Variable summary
$summary | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $root 'summary.json')
