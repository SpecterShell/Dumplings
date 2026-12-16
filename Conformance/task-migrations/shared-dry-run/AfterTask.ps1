#Requires -Version 7.6
# SPDX-License-Identifier: MIT

param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

if (!$Context.Task.InvocationSucceeded) { return }
$task = $Context.Task
[ordered]@{
  outcome    = $task.PendingTaskUpdate.Outcome
  accepted   = $task.PendingTaskUpdate.Accepted
  state      = $task.CurrentState
  status     = @($task.Status)
  io         = @($Global:DryRunIo)
  dryReturns = @($task.Logs | Where-Object { $_ -like "Publication 'offline-pub': Planned*" }).Count
} | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath (Join-Path $Context.RootPath 'observed.json')
