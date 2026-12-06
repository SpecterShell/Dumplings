#Requires -Version 7.4
# Reuse the real PackageTask/effect recorder in a fresh process only.
. "$PSScriptRoot/../custom-single/Replay.ps1"

function Get-FallbackProposal([string]$Source) {
  $start = $Source.IndexOf('# Case 0: Force submit the manifest')
  if ($start -lt 0) { throw 'Missing lifecycle boundary.' }
  $tail = $Source.Substring($start)
  $tokens = $errors = $null
  $ast = [Management.Automation.Language.Parser]::ParseInput($Source, [ref]$tokens, [ref]$errors)
  $switches = @($ast.FindAll({ param($n) $n -is [Management.Automation.Language.SwitchStatementAst] }, $true))
  if ($errors -or $switches.Count -ne 1) { throw 'Expected one valid switch.' }
  $switch = $switches[0]
  if ($switch.Default -or $switch.Clauses.Count -ne 1 -or
    $switch.Flags -ne [Management.Automation.Language.SwitchFlags]::Regex -or $switch.Label -or
    $switch.Condition.Extent.Text -cne '$this.Check()' -or
    $switch.Clauses[0].Item1.Extent.Text -cne "'Updated|Rollbacked'" -or
    $switch.Clauses[0].Item2.Statements[-1] -isnot [Management.Automation.Language.ReturnStatementAst] -or
    $switch -eq $ast.EndBlock.Statements[-1] -or $switch.Parent -ne $ast.EndBlock -or
    $tail -notmatch '\$this\.CurrentState\.Installer\[0\]\.InstallerSha256 -eq \$this\.LastState\.Installer\[0\]\.InstallerSha256') {
    throw 'Unsupported fallback decision.'
  }
  $after = $tail.Replace('switch -Regex ($this.Check())', '$FallbackUpdate = Get-DumplingsTaskUpdate -Context $this -RecordCheck' + "`r`n" + 'switch -Regex ($FallbackUpdate.StatusFlags -join ''|'')')
  $after = $after.Replace('$this.Write()', 'Write-DumplingsTaskState -Context $this').Replace('$this.Message()', 'Send-DumplingsTaskMessage -Context $this -FollowLog').Replace('$this.Submit()', 'Submit-DumplingsTaskManifest -Context $this')
  @{ Before = $tail; After = $after; Proposal = $Source.Substring(0, $start) + $after }
}

function Get-FallbackCases {
  @{ Id = 'same'; Prior = '2026.2'; SameHash = $true; SameTag = $true; Effects = ''; Flags = '' }
  @{ Id = 'ignored-hash'; Prior = '2026.2'; SameTag = $true; Effects = ''; Flags = '' }
  @{ Id = 'changed-hash'; Prior = '2026.2'; Effects = 'Print,Write,Queue,Queue,Submit'; Flags = ''; Ignore = $true }
  @{ Id = 'changed-tag-same-hash'; Prior = '2026.2'; SameHash = $true; Effects = 'Write'; Flags = '' }
  @{ Id = 'updated'; Prior = '2026.1'; SameTag = $true; Effects = 'Print,Write,Queue,Queue,Submit'; Flags = 'Updated' }
  @{ Id = 'updated-and-changed'; Prior = '2026.1'; SourceChange = $true; Effects = 'Print,Write,Queue,Queue,Submit'; Flags = 'Updated|Changed' }
  @{ Id = 'rollback'; Prior = '2027.1'; Effects = 'Print,Write,Queue,Queue,Submit'; Flags = 'Rollbacked' }
  @{ Id = 'new'; Effects = 'Print,Write'; Flags = 'New' }
  @{ Id = 'forced'; Prior = '2026.2'; Force = $true; Effects = 'Print,Write,Queue,Queue,Submit'; Flags = '' }
  @{ Id = 'forced-new'; Force = $true; Effects = 'Print,Write,Queue,Queue,Submit'; Flags = 'New' }
  @{ Id = 'version-only'; Prior = '2026.2'; SourceChange = $true; VersionOnly = $true; Effects = 'Print,Write,Queue,Queue,Submit'; Flags = ''; Ignore = $true }
  @{ Id = 'disabled'; Prior = '2026.2'; Disabled = $true; Effects = 'Print,Write'; Flags = ''; Ignore = $true }
  @{ Id = 'invalid-version'; Prior = '2026.1'; InvalidVersion = $true; Effects = ''; Flags = ''; Error = 'The current state has an empty Version' }
  @{ Id = 'invalid-url'; Prior = '2026.1'; InvalidUrl = $true; Effects = ''; Flags = ''; Error = 'One of the installer entries in the current state has an empty InstallerUrl' }
  @{ Id = 'download-error'; Prior = '2026.2'; DownloadError = $true; Effects = ''; Flags = ''; Error = 'fixture download failed' }
  @{ Id = 'hash-error'; Prior = '2026.2'; HashError = $true; Effects = ''; Flags = ''; Error = 'fixture hash failed' }
}

function Invoke-FallbackObservation($Code, $Case, $Reader, [switch]$Legacy) {
  # The shared observer supplies pre-discovered state. Keep the real reader body,
  # replacing only its external download and hash boundaries.
  $setup = {
    if (!$Case.Force) { $Global:DumplingsPreference.Remove('Force') }
    $ETag = if ($Case.SameTag) { 'old-tag' } else { 'new-tag' }
    $this.LastState.ETag = @('old-tag')
    if ($Case.Prior) { $this.LastState.Installer[0].InstallerSha256 = 'old-hash' }
    if ($Reader) {
      $this.CurrentState.Installer[0].Remove('InstallerSha256')
    } else {
      $this.CurrentState.Installer[0].InstallerSha256 = if ($Case.SameHash) { 'old-hash' } else { 'new-hash' }
    }
    if (!$Case.Prior) { $this.LastState.Clear() }
    function Get-TempFile($Uri) {
      Add-CustomSingleSnapshot Download $this @{ Uri = $Uri }
      if ($Case.DownloadError) { throw 'fixture download failed' }
      Join-Path $this.Path 'borrowed-fixture.exe'
    }
    function Get-FileHash($Path, $Algorithm) {
      Add-CustomSingleSnapshot Hash $this @{ Path = $Path; Algorithm = $Algorithm }
      if ($Case.HashError) { throw 'fixture hash failed' }
      @{ Hash = if ($Case.SameHash) { 'old-hash' } else { 'new-hash' } }
    }
  }.ToString()
  $wrapped = [scriptblock]::Create($setup + "`r`n" + $Reader + "`r`n" + $Code)
  Invoke-SingleObservation $wrapped $Case $false -Legacy:$Legacy
}

function Assert-FallbackBaseline($Observation, $Case, [bool]$Tracked) {
  $effects = @($Observation.Events.Where({ $_.Action -in 'Print', 'Write', 'Queue', 'Submit' }).Action) -join ','
  $expected = $Case.Effects
  $ignore = [bool]$Case.Ignore
  if (!$Tracked) {
    if ($Case.Id -eq 'ignored-hash') { $expected = 'Print,Write,Queue,Queue,Submit'; $ignore = $true }
    if ($Case.Id -eq 'changed-tag-same-hash') { $expected = '' }
  }
  if ($effects -cne $expected -or $Observation.Status -cne $Case.Flags -or
    $Observation.Error -cne $Case.Error -or [bool]$Observation.Config.IgnorePRCheck -ne $ignore) {
    throw "Baseline $($Case.Id): effects=$effects flags=$($Observation.Status) error=$($Observation.Error) ignore=$($Observation.Config.IgnorePRCheck)"
  }
  if ($Tracked -and $Case.Id -eq 'changed-tag-same-hash' -and
    ($Observation.State.ETag -join ',') -cne 'old-tag,new-tag') { throw 'ETag history was not retained.' }
  if ($Tracked -and $Case.SameTag -and $Case.Id -in 'same', 'ignored-hash' -and
    $Observation.Events.Where({ $_.Action -eq 'Download' }).Count) { throw 'Unchanged ETag downloaded an installer.' }
}
