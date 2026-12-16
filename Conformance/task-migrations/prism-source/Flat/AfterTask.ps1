#Requires -Version 7.6
param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

if (!$Context.Task.InvocationSucceeded) { return }
. (Join-Path $PSScriptRoot 'ReleaseObservation.ps1')
$legacyRoot = (Join-Path $Context.Preference['PrismRepository'] 'Modules/Dumplings.Plugins') + [IO.Path]::DirectorySeparatorChar
foreach ($module in Get-Module -All) {
  if ($module.Name -eq 'PackageModule' -or ($module.Path -and $module.Path.StartsWith($legacyRoot, [StringComparison]::OrdinalIgnoreCase))) {
    throw "Flat Prism replay loaded the PackageModule umbrella or checkout source: $($module.Path)"
  }
}
if ($global:PrismFlatReplay.Variant -ceq 'Provider') {
  $expectedReader = [IO.Path]::GetFullPath((Join-Path $Context.Preference['PrismStageModules'] 'Source.GitHubRelease/Libraries/Read-GitHubRelease.ps1'))
  $expectedClient = [IO.Path]::GetFullPath((Join-Path $Context.Preference['PrismStageModules'] 'Network.GitHub/Network.GitHub.psm1'))
  if ([IO.Path]::GetFullPath($Context.SourceBinding.ScriptPath) -ine $expectedReader -or [IO.Path]::GetFullPath($Context.SourceBinding.Services['github-api']) -ine $expectedClient) {
    throw 'Core did not bind the installed Prism reader and client.'
  }
}

$task = $Context.Task
$candidate = $task.PendingTaskUpdate.CandidateState
$date = $candidate['ReleaseTime']
$state = Copy-Object $task.CurrentState
if ($global:PrismFlatReplay.Variant -ceq 'Frozen') {
  # V1 mirrors signer history into release state; V2 keeps it separate.
  $null = $state.Remove('InstallerSignatures')
}
$files = [ordered]@{}
foreach ($file in Get-ChildItem -LiteralPath (Join-Path $Context.OutputPath 'WinGet') -Filter '*.yaml' -File -Recurse -ErrorAction SilentlyContinue) {
  $files[[IO.Path]::GetRelativePath($Context.OutputPath, $file.FullName)] = (Get-FileHash -LiteralPath $file.FullName).Hash
}
$logs = @(Get-ChildItem -LiteralPath $task.Path -Filter 'Log_*.yaml' | Sort-Object Name)
$statePath = Join-Path $task.Path 'State.yaml'
$newLog = $logs | Where-Object { $_.Name -cne 'Log_1.yaml' } | Select-Object -First 1
[ordered]@{
  state = $state; signatures = $task.InstallerSignatureRecords; status = $task.Status; logs = $task.Logs
  events = $global:PrismFlatReplay.Events; printed = $global:PrismFlatReplay.Printed; messages = $global:PrismFlatReplay.Messages
  manifests                = $files
  stateOnDisk              = if (Test-Path -LiteralPath $statePath) { Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Yaml -Ordered }
  logOnDisk                = if ($null -ne $newLog) { Get-Content -LiteralPath $newLog.FullName -Raw | ConvertFrom-Yaml -Ordered }
  release                  = Get-PrismReleaseObservation $global:PrismFlatReplay.Release
  candidate = $candidate; shouldWrite = [bool]$task.PendingTaskUpdate.ShouldWrite
  candidateReleaseTimeType = if ($null -ne $date) { $date.GetType().FullName }
  candidateReleaseTimeKind = if ($date -is [datetime]) { $date.Kind.ToString() }
} | ConvertTo-Json -Depth 80 | Set-Content -LiteralPath (Join-Path $Context.RootPath 'observed.json')
[ordered]@{
  worker = $Context.WorkerName; runspace = [runspace]::DefaultRunspace.InstanceId.ToString()
  releaseCaller = $global:PrismFlatReplay.ExpectedCaller
} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $Context.RootPath 'invocation.json')
