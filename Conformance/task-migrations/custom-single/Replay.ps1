# Run only in a fresh pwsh process. The recorders replace process-local module boundaries.
. "$PSScriptRoot/../custom/NativeReplay.ps1"

function Initialize-SingleReplay($Scratch) {
  $global:CustomSingleScratch = $Scratch
  function global:Write-Log {
    param([Parameter(ValueFromPipeline)]$Object, $Level)
    process {
      if ($Object -notlike 'Writing current state to log file *' -and $Object -notlike 'Linking current state to the latest log file *') {
        $global:CustomSingleEvents.Add(@{ Action = 'Log'; Text = [string]$Object; Level = [string]$Level })
      }
    }
  }
  function global:Show-Markdown {
    param([Parameter(ValueFromPipeline)]$InputObject)
    process { Add-CustomSingleSnapshot Print $global:CustomSingleTask @{ Markdown = $InputObject } }
  }
  function global:Add-CustomSingleSnapshot($Action, $Task, $Extra) {
    $global:CustomSingleEvents.Add(@{
        Action = $Action; State = Copy-Object $Task.CurrentState; Prior = Copy-Object $Task.LastState
        Config = Copy-Object $Task.Config; Files = Copy-Object $Task.InstallerFiles
        Status = $global:CustomSingleTask.Status.ToArray(); Logs = $global:CustomSingleTask.Logs.ToArray()
        FollowLog = $global:CustomSingleTask.MessageEnabled; Extra = $Extra
      })
  }
  & (Get-Module TaskEffects -All | Select-Object -First 1) {
    function script:Register-PackageTaskCachedInstallerSignature {
      param($Task)
      Add-CustomSingleSnapshot Write $Task
    }
    function script:Send-QueuedTelegramMessage {
      param($Message, [switch]$AsMarkdown, $QueueKey, $SessionKey)
      Add-CustomSingleSnapshot Queue $global:CustomSingleTask @{
        Text = $Message; Markdown = [bool]$AsMarkdown; QueueKey = $QueueKey; SessionKey = $SessionKey
      }
      @{ State = 'Queued' }
    }
    function script:Send-WinGetManifest {
      param($Task, [switch]$SkipInstallerAnalysis)
      Add-CustomSingleSnapshot Submit $Task @{ SkipInstallerAnalysis = [bool]$SkipInstallerAnalysis }
    }
  }
  if (!(Get-Command Send-DumplingsTaskMessage).Parameters.ContainsKey('FollowLog')) { throw 'PackageModule lacks -FollowLog.' }
}

function Remove-SingleReplay {
  # Remove only the local recorders. The real commands come from sibling modules.
  & (Get-Module TaskEffects -All | Select-Object -First 1) {
    foreach ($Name in 'Register-PackageTaskCachedInstallerSignature', 'Send-QueuedTelegramMessage', 'Send-WinGetManifest') {
      if ((Get-Command $Name).ModuleName -eq 'TaskEffects') { Remove-Item -LiteralPath "Function:\$Name" }
    }
  }
  Remove-Item Function:\Write-Log, Function:\Show-Markdown, Function:\Add-CustomSingleSnapshot -ErrorAction Ignore
}

function Invoke-SingleObservation([scriptblock]$Code, $Case, [bool]$WriteDisk, [switch]$Legacy) {
  function Get-Date([string]$Format) {
    if ($Format -cne 'yyyyMMdd') { throw "Unexpected date format: $Format" }
    '20261203'
  }
  $global:CustomSingleEvents = [Collections.Generic.List[object]]::new()
  $Global:DumplingsPreference = @{
    Force = $Case.Force; EnableMessage = !$Case.Disabled; EnableSubmit = !$Case.Disabled
    EnableWrite = $WriteDisk -and !$Case.Disabled; Dry = $true
  }
  $Global:DumplingsStorage = @{ __DumplingsWinGetSubmissionClaims = [Collections.Concurrent.ConcurrentDictionary[string, string]]::new() }
  $properties = @{
    Name = 'Example.Fixture'; Path = $global:CustomSingleScratch
    Config = @{
      WinGetIdentifier = 'Example.Fixture.2026'; CheckVersionOnly = [bool]$Case.VersionOnly; Notes = 'fixture pre-check log'
    }
  }
  $task = if ($Legacy) { [PackageTask]::new($properties) }
  else { New-DumplingsPackageTaskContext -Properties $properties }
  try {
    $global:CustomSingleTask = $task
    $url = 'https://cdn.test/setup.exe'
    $priorUrl = if ($Case.SourceChange) { 'https://other.test/setup.exe' } elseif ($Case.Changed) { "$url?old" } else { $url }
    $task.CurrentState.Version = if ($Case.InvalidVersion) { '' } else { '2026.2' }
    $task.CurrentState.Hash = 'candidate'
    $task.CurrentState.Installer = @([ordered]@{ Architecture = 'x64'; InstallerUrl = $(if (!$Case.InvalidUrl) { $url }) })
    $task.CurrentState.Locale = @(@{ Locale = 'en-US'; Key = 'ReleaseNotes'; Value = 'offline fixture' })
    $task.InstallerFiles[$url] = Join-Path $task.Path 'borrowed-fixture.exe'
    if ($Case.Prior) {
      $task.Status.Clear()
      $task.LastState.Version = $Case.Prior
      $task.LastState.Hash = 'prior'
      $task.LastState.Installer = @(@{ InstallerUrl = $priorUrl })
    }
    $failure = $null
    if (!$Legacy) { $Code = ConvertTo-NativeCustomReplay $Code }
    try { $null = & { param($this, $Lifecycle) & $Lifecycle } $task $Code } catch {
      if (!$Case.Error) { throw }
      $failure = $_.Exception.GetBaseException().Message
    }
    $disk = if ($task.WrittenStatePath) {
      $state = [IO.File]::ReadAllText((Join-Path $task.Path 'State.yaml'))
      if ($state -cne [IO.File]::ReadAllText($task.WrittenStatePath)) { throw 'State link differs from the write log.' }
      Remove-Item -LiteralPath (Join-Path $task.Path 'State.yaml'), $task.WrittenStatePath -Force
      $state
    }
    @{
      Status = $task.Status -join '|'; Logs = $task.Logs.ToArray(); FollowLog = $task.MessageEnabled
      State = Copy-Object $task.CurrentState; Prior = Copy-Object $task.LastState
      Config = Copy-Object $task.Config; Files = Copy-Object $task.InstallerFiles
      Events = $global:CustomSingleEvents.ToArray(); Error = $failure; Disk = $disk
    }
  } finally {
    if ($Legacy) { $task.Dispose() }
    else { $task.ArtifactOwner.Dispose() }
    $global:CustomSingleTask = $null
  }
}

function Get-SingleCases {
  @{ Id = 'updated'; Prior = '2026.1'; Flags = 'Updated' }
  @{ Id = 'updated-and-changed'; Prior = '2026.1'; SourceChange = $true; Flags = 'Updated|Changed' }
  @{ Id = 'rollback'; Prior = '2027.1'; SourceChange = $true; Flags = 'Rollbacked' }
  @{ Id = 'rollback-disabled'; Prior = '2027.1'; Disabled = $true; Flags = 'Rollbacked' }
  @{ Id = 'unchanged'; Prior = '2026.2'; Flags = ''; Default = $true }
  @{ Id = 'changed'; Prior = '2026.2'; Changed = $true; Flags = 'Changed'; Default = $true }
  @{ Id = 'new'; Flags = 'New'; Default = $true }
  @{ Id = 'forced'; Prior = '2027.1'; Force = $true; Flags = 'Changed|Updated' }
  @{ Id = 'forced-new'; Force = $true; Flags = 'New|Changed|Updated' }
  @{ Id = 'version-only'; Prior = '2026.2'; SourceChange = $true; VersionOnly = $true; Flags = ''; Default = $true }
  @{ Id = 'invalid-version'; Prior = '2026.1'; InvalidVersion = $true; Flags = ''; Error = 'The current state has an empty Version' }
  @{ Id = 'invalid-url'; Prior = '2026.1'; InvalidUrl = $true; Flags = ''; Error = 'One of the installer entries in the current state has an empty InstallerUrl' }
}

function Assert-SingleBaseline($Observation, $Case, $Kind) {
  $actions = @($Observation.Events.Where({ $_.Action -ne 'Log' }).Action) -join ','
  $expected = if ($Case.Error) { '' } elseif ($Case.Disabled) { 'Print,Write' } else { 'Print,Write,Queue,Queue,Submit' }
  if ($actions -cne $expected -or $Observation.Status -cne $Case.Flags -or
    $Observation.Error -cne $Case.Error -or $Observation.FollowLog -ne (!$Case.Error) -or
    [bool]$Observation.Config.IgnorePRCheck -ne [bool]$Case.Default) {
    throw "Legacy expectation failed for $($Case.Id): flags=$($Observation.Status); actions=$actions; error=$($Observation.Error)"
  }
  if ($Case.Error) { return }
  $write = $Observation.Events.Where({ $_.Action -eq 'Write' })[0]
  $url = $write.State.Installer[0].InstallerUrl
  $expectedUrl = $Kind -eq 'cache-bust/cache-bust' ? "$($url)?t=20261203" : $url
  if ($url -cne 'https://cdn.test/setup.exe' -or $Observation.State.Installer[0].InstallerUrl -cne $expectedUrl) {
    throw "Unexpected action-time installer URL in $($Case.Id)"
  }
}

function Assert-SingleObservation($Before, $After, $Id) {
  foreach ($key in $Before.Keys) {
    if (!(Test-ObjectValueEqual $Before[$key] $After[$key])) { throw "$Id diverged in $key" }
  }
}
