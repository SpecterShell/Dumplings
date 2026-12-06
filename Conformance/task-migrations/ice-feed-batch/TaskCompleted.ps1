#Requires -Version 7.4
param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

$replay = $global:IceFeedReplay
[ordered]@{
  Outcome = $Context.Outcome; Requests = $replay.Requests.ToArray(); Denied = $replay.Denied.ToArray()
  State = $Context.Task.CurrentState; Ice = $Context.Task.IceSnapshot; Deliveries = $replay.Deliveries.ToArray()
} | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath "$($Context.RootPath)/$($Context.TaskName).json"
foreach ($key in 'Requests', 'Denied', 'Deliveries') { $replay[$key].Clear() }
