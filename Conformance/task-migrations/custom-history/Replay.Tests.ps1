#Requires -Version 7.6
param([int[]]$Batch = @(1, 2, 3, 4, 5, 6, 7), [string]$EvidencePath, [string]$FixturePath, [string]$BeforePath)
BeforeDiscovery {
  if ($FixturePath) {
    if (-not $BeforePath -or -not (Test-Path -LiteralPath $BeforePath)) { throw 'Full batch replay requires the frozen before tree' }
    $rows = @(Get-Content -LiteralPath $FixturePath -Raw | ConvertFrom-Json -AsHashtable | Where-Object Batch -In $Batch)
  } else {
    . "$PSScriptRoot/Tools.ps1"
    $source = [IO.File]::ReadAllText("$PSScriptRoot/Policy.ps1")
    $rows = @(foreach ($policy in (Get-Content -LiteralPath "$PSScriptRoot/policies.json" -Raw | ConvertFrom-Json)) {
        $before = $source.Replace("'New|Changed|Updated|Rollbacked'", "'$($policy.Pattern)'")
        @{ File = "$($policy.Name)/Script.ps1"; Batch = 1; Before = $before; After = Convert-HistoryScript $before }
      })
  }
}
Describe 'Custom history ordered replay' -Tag Offline {
  BeforeAll {
    $root = (Resolve-Path "$PSScriptRoot/../../..").Path
    Import-Module "$root/Core/Libraries/Logging.psm1" -Global
    . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package, Content.Html, Content.Format
    . "$root/Modules/Dumplings.Plugins/Tests/Support/LegacyTaskModels/Import.ps1"
    . "$PSScriptRoot/Tools.ps1"
    . "$PSScriptRoot/../custom/NativeReplay.ps1"
    $saved = @{}
    foreach ($name in 'DumplingsPreference', 'DumplingsStorage') {
      $variable = Get-Variable $name -Scope Global -ErrorAction Ignore
      if ($variable) { $saved[$name] = $variable.Value }
    }
    $Global:DumplingsStorage = [hashtable]::Synchronized(@{})
    $oldToken = $env:TG_BOT_TOKEN
    $oldChat = $env:TG_CHAT_ID
    $env:TG_BOT_TOKEN = 'offline'
    $env:TG_CHAT_ID = 'offline'
    $observations = [Collections.Generic.List[object]]::new()
    function Invoke-Policy($this, $block, $Known, $Failure, [switch]$Legacy) {
      $events = [Collections.Generic.List[string]]::new()
      $OldReleases = [ordered]@{}
      if ($Known) { $OldReleases[$this.CurrentState.Version] = [ordered]@{ ReleaseTime = '2000-01-01' } }
      $OldReleasesPath = Join-Path $this.Path 'Releases.yaml'
      $queue.Clear()
      $printed.Clear()
      $errorText = $null
      try { & $block } catch { $events.Add('Throw'); $errorText = $_.Exception.Message }
      # Exercise FollowLog after the switch, including disabled message transport.
      if ($Legacy) { $this.Log('post-switch log', 'Info') }
      else { Write-DumplingsTaskLog -Context $this -Message 'post-switch log' -Level Info }
      $logPath = Join-Path $this.Path 'Log_1.yaml'
      $state = if (Test-Path -LiteralPath $logPath) { (Get-Content -LiteralPath $logPath -Raw | ConvertFrom-Yaml -Ordered).State }
      $history = if (Test-Path -LiteralPath $OldReleasesPath) { Get-Content -LiteralPath $OldReleasesPath -Raw | ConvertFrom-Yaml -Ordered }
      return [ordered]@{
        Events = $events.ToArray(); Status = $this.Status.ToArray(); State = $this.CurrentState
        History = $OldReleases; WrittenHistory = $history; WrittenState = $state
        MessageEnabled = $this.MessageEnabled; Queue = $queue.ToArray(); Printed = $printed.ToArray()
        Logs = $this.Logs.ToArray(); Error = $errorText; Pending = [bool]$this.PendingTaskUpdate
      }
    }
    function New-HistoryContext($Dir, $Scenario, [switch]$Legacy) {
      $null = New-Item -ItemType Directory -Path $Dir -Force
      Set-Content -LiteralPath "$Dir/Script.ps1" -Value '# offline receiver'
      $properties = @{ Name = 'HistoryReplay'; Path = $Dir; Config = @{ CheckVersionOnly = $Scenario.VersionOnly; WinGetIdentifier = 'Offline.History' } }
      $task = if ($Legacy) { [PackageTask]::new($properties) }
      else { New-DumplingsPackageTaskContext -Properties $properties }
      $task.CurrentState = [ordered]@{ Version = '2'; Installer = @(@{ InstallerUrl = 'https://example.org/new.exe' }); Locale = @() }
      $task.LastState = [ordered]@{ Version = $Scenario.Last; Installer = @(@{ InstallerUrl = $Scenario.Url }); Locale = @() }
      $task.Status.Clear()
      if ($Scenario.New) { $task.Status.Add('New'); $task.LastState.Version = $null }
      return $task
    }
    $scenarios = @(
      @{ Id = 'new'; New = $true; Last = ''; Url = 'https://example.org/new.exe' },
      @{ Id = 'same'; Last = '2'; Url = 'https://example.org/new.exe' },
      @{ Id = 'changed'; Last = '2'; Url = 'https://example.org/old.exe' },
      @{ Id = 'updated'; Last = '1'; Url = 'https://example.org/new.exe' },
      @{ Id = 'updated-changed'; Last = '1'; Url = 'https://example.org/old.exe' },
      @{ Id = 'rollback'; Last = '3'; Url = 'https://example.org/old.exe' },
      @{ Id = 'forced'; Last = '3'; Url = 'https://example.org/old.exe'; Force = $true },
      @{ Id = 'version-only'; Last = '2'; Url = 'https://example.org/old.exe'; VersionOnly = $true },
      @{ Id = 'forced-new'; New = $true; Last = ''; Url = 'https://example.org/new.exe'; Force = $true }
    )
    $queue = [Collections.Generic.List[object]]::new()
    $printed = [Collections.Generic.List[string]]::new()
    Mock Show-Markdown { $printed.Add([string]$InputObject) }
    Mock Show-Markdown -ModuleName TaskEffects { $printed.Add([string]$InputObject) }
    Mock Write-Log {}
    Mock Write-Log -ModuleName TaskEffects {}
    Mock Add-MessageQueueRequest -ModuleName MessageQueue {
      $queue.Add([ordered]@{ Text = $Payload.Message; Key = $QueueKey; Session = $SessionKey })
      [pscustomobject]@{ State = 'Queued' }
    }
    Mock Invoke-WebRequest { throw 'Unexpected network request' }
    Mock Invoke-RestMethod { throw 'Unexpected network request' }
    Mock Submit-DumplingsTaskManifest { throw 'Custom history must not submit' }
  }
  AfterAll {
    $env:TG_BOT_TOKEN = $oldToken
    $env:TG_CHAT_ID = $oldChat
    if ($EvidencePath) {
      $null = New-Item -ItemType Directory -Path $EvidencePath -Force
      $observations | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath (Join-Path $EvidencePath 'replay.json') -Encoding utf8
    }
    foreach ($name in 'DumplingsPreference', 'DumplingsStorage') {
      if ($saved.Contains($name)) { Set-Variable $name $saved[$name] -Scope Global }
      else { Remove-Variable $name -Scope Global -ErrorAction Ignore }
    }
  }
  It 'batch <Batch> preserves <File>' -ForEach $rows {
    $After | Should -BeExactly (Convert-HistoryScript $Before)
    if ($FixturePath) {
      [IO.File]::ReadAllText((Join-Path $BeforePath $File)) | Should -BeExactly $Before
    }
    $beforeSwitch = Get-HistorySwitch $Before
    $afterSwitch = Get-HistorySwitch $After
    $afterSwitch.Clauses[0].Item2.Extent.Text | Should -BeExactly $beforeSwitch.Clauses[0].Item2.Extent.Text
    $legacy = Get-PolicyReplay $Before
    $modern = ConvertTo-NativeCustomReplay (Get-PolicyReplay $After)
    $count = 0
    $taskRoot = Join-Path $TestDrive ($File.Split('/')[0])
    foreach ($scenario in $scenarios) {
      foreach ($known in $false, $true) {
        foreach ($gate in 0..4) {
          $Global:DumplingsPreference = @{ EnableWrite = [bool]($gate -band 1); EnableMessage = [bool]($gate -band 2); EnableSubmit = $gate -ne 0; Dry = $false; Force = [bool]$scenario.Force }
          if ($gate -eq 4) { $Global:DumplingsPreference.Remove('EnableWrite'); $Global:DumplingsPreference.Remove('EnableMessage') }
          $a = New-HistoryContext "$taskRoot/$count/a" $scenario -Legacy
          $b = New-HistoryContext "$taskRoot/$count/b" $scenario
          try {
            $expected = Invoke-Policy $a $legacy $known '' -Legacy
            $actual = Invoke-Policy $b $modern $known ''
            $actual.Pending | Should -BeTrue
            $expected.Remove('Pending'); $actual.Remove('Pending')
            (Test-ObjectValueEqual $expected $actual) | Should -BeTrue -Because "$File/$($scenario.Id)/known=$known/gate=$gate must preserve ordered real effects"
            $actual.Error | Should -BeNullOrEmpty
            $flags = switch ($scenario.Id) {
              'new' { 'New' }
              'changed' { 'Changed' }
              'updated' { 'Updated' }
              'updated-changed' { 'Updated'; 'Changed' }
              'rollback' { 'Rollbacked' }
              'forced' { 'Changed'; 'Updated' }
              'forced-new' { 'New'; 'Changed'; 'Updated' }
            }
            ($actual.Status -join '|') | Should -BeExactly ($flags -join '|')
            $enrich = ($flags -join '|') -match $beforeSwitch.Clauses[0].Item1.Value
            $orderedEvents = [Collections.Generic.List[string]]::new()
            if ($enrich) {
              $steps = @($beforeSwitch.Clauses[0].Item2.Statements)
              for ($i = 0; $i -lt $steps.Count; $i++) {
                if ($steps[$i].Extent.Text -match '^\$OldReleases\[') { $orderedEvents.Add('HistoryMutation') }
                elseif ($steps[$i].Extent.Text -match '^if \(\$Global:DumplingsPreference.Contains') {
                  if ($Global:DumplingsPreference.EnableWrite) { $orderedEvents.Add('HistoryWrite') }
                } else { $orderedEvents.Add("Metadata:$i") }
              }
            }
            if ($scenario.Id -notin 'same', 'version-only', 'rollback') {
              $orderedEvents.Add('Print'); $orderedEvents.Add('StateWrite')
              if ($scenario.Id -eq 'forced-new') { $orderedEvents.Add('Print'); $orderedEvents.Add('StateWrite') }
              if ($scenario.Id -eq 'changed') { $orderedEvents.Add('Message') }
            } elseif ($scenario.Id -eq 'rollback' -and -not $known -and -not $enrich) {
              $orderedEvents.Add('Print'); $orderedEvents.Add('Message')
            }
            $orderedEvents.Add('End')
            ($actual.Events -join '|') | Should -BeExactly ($orderedEvents -join '|')
            [bool]$actual.WrittenState | Should -Be ([bool]$Global:DumplingsPreference.EnableWrite -and $scenario.Id -notin 'same', 'version-only', 'rollback')
            [bool]$actual.WrittenHistory | Should -Be ([bool]$Global:DumplingsPreference.EnableWrite -and $enrich)
            $notifies = $scenario.Id -eq 'changed' -or ($scenario.Id -eq 'rollback' -and -not $known -and -not $enrich)
            if ($notifies) {
              $actual.MessageEnabled | Should -BeTrue
              $actual.Queue.Count | Should -Be ($Global:DumplingsPreference.EnableMessage ? 2 : 0)
            }
            if ($scenario.Id -eq 'rollback') {
              $actual.Events | Should -Not -Contain 'StateWrite'
              if (-not $notifies) { $actual.Events | Should -Not -Contain 'Message' }
            }
            if ($scenario.Id -in 'updated', 'updated-changed') { $actual.Events | Should -Not -Contain 'Message' }
            $observations.Add([ordered]@{
                File = $File; Batch = $Batch; Scenario = $scenario.Id; Known = $known; Gate = $gate; Pass = $true
                ExpectedFlags = @($flags); ExpectedEvents = $orderedEvents.ToArray(); Actual = $actual
              })
            $count++
          } finally { $a.Dispose(); $b.ArtifactOwner.Dispose() }
        }
      }
    }
    foreach ($failure in 'Metadata', 'HistoryWrite', 'Return') {
      $Global:DumplingsPreference = @{ EnableWrite = $true; EnableMessage = $true; Dry = $false }
      $a = New-HistoryContext "$taskRoot/failure-$failure/a" $scenarios[4] -Legacy
      $b = New-HistoryContext "$taskRoot/failure-$failure/b" $scenarios[4]
      try {
        $expected = Invoke-Policy $a $legacy $false $failure -Legacy
        $actual = Invoke-Policy $b $modern $false $failure
        $expected.Remove('Pending'); $actual.Remove('Pending')
        (Test-ObjectValueEqual $expected $actual) | Should -BeTrue -Because "$File must retain $failure boundaries"
        $actual.Events | Should -Not -Contain 'StateWrite'
        if ($failure -eq 'Return') { $actual.Events | Should -Contain 'Return'; $actual.Events | Should -Not -Contain 'End' }
        else { $actual.Error | Should -Not -BeNullOrEmpty; $actual.Events | Should -Contain 'Throw' }
        $observations.Add([ordered]@{ File = $File; Batch = $Batch; Failure = $failure; Pass = $true; Expected = $expected; Actual = $actual })
      } finally { $a.Dispose(); $b.ArtifactOwner.Dispose() }
    }
    # Verify Dry = $true suppresses snapshot disk writes even when EnableWrite is true.
    $Global:DumplingsPreference = @{ EnableWrite = $true; EnableMessage = $false; EnableSubmit = $false; Dry = $true }
    $dryCtx = New-HistoryContext "$taskRoot/dry-check" $scenarios[3]
    try {
      $dryRes = Invoke-Policy $dryCtx $modern $false ''
      $dryRes.WrittenState | Should -BeNullOrEmpty
      @(Get-ChildItem -LiteralPath $dryCtx.Path -Filter 'Log_*.yaml' -File).Count | Should -Be 0
    } finally { $dryCtx.ArtifactOwner.Dispose() }
    $observations.Add([ordered]@{ File = $File; Batch = $Batch; Comparisons = $count + 3; Pass = $true; Metadata = 'opaque ordered statements, unchanged source' })
    Should -Invoke Submit-DumplingsTaskManifest -Exactly -Times 0
    Should -Invoke Invoke-WebRequest -Exactly -Times 0
    Should -Invoke Invoke-RestMethod -Exactly -Times 0
  }
}
