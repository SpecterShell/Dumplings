#Requires -Version 7.4
param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

if ($Context.TaskName.StartsWith('CrystalDewWorld.', [StringComparison]::Ordinal)) {
  & "$PSScriptRoot/FeedTaskCompleted.ps1" -Context $Context
}
