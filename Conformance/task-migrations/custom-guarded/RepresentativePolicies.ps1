#Requires -Version 7.4
# Small synthetic lifecycle fixtures for unparameterized Pester discovery.
$template = @'
switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    Invoke-GuardedEnrichment $this
    $this.Print()
    $this.Write()
  }
  'Changed|Updated' {
    $this.Message()
  }
  'Updated' {
__SUBMISSION__
  }
}
'@
$branches = [ordered]@{
  'major-gate'           = @'
    if ($this.CurrentState.Version.Split('.')[0] -ne $this.Config.WinGetIdentifier.Split('.')[-1]) {
      $this.Log('Major version requires manual review', 'Error')
    } else {
      $this.Submit()
    }
'@
  'manual-warning'       = @'
    $this.Log('This package requires manual submission', 'Warning')
'@
  'archive-resubmission' = @'
    $this.Submit()
    if (-not $this.Status.Contains('New')) {
      $this.CurrentState = $this.LastState
      $this.CurrentState.Installer = @(@{ InstallerUrl = "https://archive.invalid/$($this.CurrentState.Version)/setup.exe" })
      $this.ResetMessage()
      $this.Config.IgnorePRCheck = $true
      try {
        $this.Submit()
      } catch {
        $this.Log($_, 'Warning')
      }
    }
'@
}
foreach ($group in $branches.Keys) {
  $before = $template.Replace('__SUBMISSION__', $branches[$group])
  $after = '$TaskUpdate = Get-DumplingsTaskUpdate -Context $this -RecordCheck' + "`r`n" + $before.
  Replace('$this.Check()', "`$TaskUpdate.StatusFlags -join '|'").
  Replace('$this.Write()', 'Write-DumplingsTaskState -Context $this').
  Replace('$this.Message()', 'Send-DumplingsTaskMessage -Context $this -FollowLog').
  Replace('$this.Submit()', 'Submit-DumplingsTaskManifest -Context $this')
  @{
    File         = "representative/$group"
    Group        = $group
    MatchingGate = 'match'
    BeforeReplay = $before
    AfterReplay  = $after
  }
}
