#Requires -Version 7.4
class CustomActionReplayTask : PackageTask {
  [Collections.Generic.List[string]]$Effects = @()
  [string]$Printed

  CustomActionReplayTask([string]$Path, [bool]$VersionOnly) : base('CustomAction', $Path, @{
      WinGetIdentifier = 'Example.CustomAction'; CheckVersionOnly = $VersionOnly
    }) {}

  [void] Print() {
    $this.Effects.Add('P')
    $this.Printed = $this.ToMarkdown()
  }
}
