#Requires -Version 7.4
param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

$task = $Context.Task
$replay = $global:PublisherIceReplay
[ordered]@{
  Outcome = $Context.Outcome; Requests = $replay.Requests.ToArray(); Denied = $replay.Denied.ToArray()
  State = $task.CurrentState; Ice = $task.IceSnapshot; Deliveries = $replay.Deliveries.ToArray()
} | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath (Join-Path $Context.RootPath 'observed.json')
