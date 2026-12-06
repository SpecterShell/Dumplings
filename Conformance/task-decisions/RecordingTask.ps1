# Load after the legacy fixture types so the base types resolve at parse time.
class DecisionReplayTask : PackageTask {
  [Collections.Generic.List[string]]$Effects = @()
  [Collections.Generic.List[string]]$Warnings = @()
  [Collections.Generic.List[string]]$CheckReturns = @()
  [object]$Decision
  [object]$PrintedReleaseTime
  [int]$EffectsBeforeCompletion

  DecisionReplayTask([Collections.IDictionary]$Properties) : base($Properties) {}
  [void] Log([string]$Text, [LogLevel]$Level) {
    if ($Level -eq 'Warning') { $this.Warnings.Add($Text) }
  }
  [string] Check() {
    $Value = ([PackageTask]$this).Check()
    $this.CheckReturns.Add($Value)
    return $Value
  }
  [void] CompleteInstallerUpdates([object]$Result) {
    $this.Decision = $Result
    $this.EffectsBeforeCompletion = $this.Effects.Count
    ([PackageTask]$this).CompleteInstallerUpdates($Result)
  }
  [void] Print() {
    $this.PrintedReleaseTime = $this.CurrentState.ReleaseTime
    $this.Effects.Add('Print')
  }
  [void] Write() { $this.Effects.Add('Write') }
  [void] Message() { $this.Effects.Add('Message') }
  [void] Submit() { $this.Effects.Add('Submit') }
}
