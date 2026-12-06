# Load after the normal PackageModule model bootstrap. Check(), logging, and both renderers remain real.
class CompareReplayTask : PackageTask {
  [Collections.Generic.List[string]]$Actions = @()
  [string]$Printed
  [string]$Queued
  [Collections.IDictionary]$Written

  CompareReplayTask([string]$Path, [bool]$VersionOnly) : base('Fixture', $Path, @{ WinGetIdentifier = 'Example.Fixture'; CheckVersionOnly = $VersionOnly }) {}
  [void] Print() { $this.Actions.Add('Print'); $this.Printed = $this.ToMarkdown() }
  [void] Write() { $this.Actions.Add('Write'); $this.Written = Copy-Object $this.CurrentState }
  [void] Message() { $this.Actions.Add('Message'); $this.MessageEnabled = $true; $this.Queued = $this.ToTelegramMarkdown() }
  [void] Submit() { $this.Actions.Add('Submit') }
}
