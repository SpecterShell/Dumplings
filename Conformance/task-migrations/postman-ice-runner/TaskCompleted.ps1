#Requires -Version 7.4
param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

$replay = $global:PostmanIceReplay
[ordered]@{
  Outcome    = $Context.Outcome
  Requests   = $replay.Requests.ToArray()
  Deliveries = $replay.Deliveries.ToArray()
  Denied     = $replay.Denied.ToArray()
} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $Context.RootPath "$($Context.TaskName).json")
$replay.Requests.Clear()
$replay.Deliveries.Clear()
$replay.Denied.Clear()
