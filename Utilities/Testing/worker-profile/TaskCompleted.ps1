# SPDX-License-Identifier: MIT
param ([Collections.IDictionary]$Context)

if (!$Context.Items.Contains('WorkerProfileStarted')) { return }
$elapsed = [Diagnostics.Stopwatch]::GetElapsedTime($Context.Items['WorkerProfileStarted']).TotalMilliseconds
$parse = if (!$Context.IsParallel) {
  $before = $Context.Items['WorkerProfileParseBefore']
  $after = $Context.Storage['__DumplingsPerformance'].Snapshot() | Where-Object Stage -CEQ 'Parsing'
  if ($after) {
    $count = $after.Count - $(if ($before) { $before.Count } else { 0 })
    if ($count -gt 0) { @{ Count = $count; Ms = $after.Milliseconds - $(if ($before) { $before.Milliseconds } else { 0 }) } }
  }
}
[ordered]@{
  Task = $Context.TaskName; Worker = $Context.WorkerName; Runspace = [runspace]::DefaultRunspace.InstanceId
  Position = $Global:DumplingsSessionStorage['ProfileOrdinal']; Ms = $elapsed; Outcome = $Context.Outcome
  Decision = $Context.Task.PendingTaskUpdate.Outcome; Version = [string]$Context.Task.CurrentState.Version
  Io = @($Global:WorkerProfileIo); Parsing = $parse
  DryReturns = @($Context.Task.Logs | Where-Object { $_ -like "Publication 'offline-pub': Planned*" }).Count
} | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $Context.OutputPath "task-$($Context.TaskName).json")
