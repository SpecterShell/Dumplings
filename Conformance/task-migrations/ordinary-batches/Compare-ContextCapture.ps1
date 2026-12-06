# Load in Pester's BeforeAll after the production command bootstrap.
function New-OrdinaryReplayContext([string]$Path, [bool]$VersionOnly) {
  $task = New-DumplingsPackageTaskContext -Properties @{
    Name   = 'Fixture'
    Path   = $Path
    Config = @{ WinGetIdentifier = 'Example.Fixture'; CheckVersionOnly = $VersionOnly }
  }
  $task | Add-Member -NotePropertyMembers @{
    Actions = [Collections.Generic.List[string]]::new()
    Printed = $null
    Queued  = $null
    Written = $null
  }
  $task
}

function Invoke-OrdinaryReplaySuffix($Task, [scriptblock]$Code, [bool]$Frozen) {
  if ($Frozen) { & { param($this, $Suffix) & $Suffix } $Task $Code }
  else { & $Code -Context $Task }
}

Mock Write-Host -ModuleName Logging {}
Mock Show-DumplingsTaskState -ModuleName TaskUpdate {
  $Context.Actions.Add('Print')
  $Context.Printed = ConvertTo-PackageTaskMessage -Task $Context -Format Markdown
}
Mock Write-DumplingsTaskState -ModuleName TaskUpdate {
  $Context.Actions.Add('Write')
  $Context.Written = Copy-Object $Context.CurrentState
}
Mock Send-DumplingsTaskMessage -ModuleName TaskUpdate {
  $Context.Actions.Add('Message')
  $Context.MessageEnabled = $true
  $Context.Queued = ConvertTo-PackageTaskMessage -Task $Context -Format Telegram
}
Mock Submit-DumplingsTaskManifest -ModuleName TaskUpdate { $Context.Actions.Add('Submit') }
