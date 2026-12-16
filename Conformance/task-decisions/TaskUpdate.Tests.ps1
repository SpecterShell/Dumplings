#Requires -Version 7.6
BeforeDiscovery {
  $ordinary = Get-Content -Raw "$PSScriptRoot/ordinary.v1.json" | ConvertFrom-Json -AsHashtable
  $tracked = Get-Content -Raw "$PSScriptRoot/tracked.v1.json" | ConvertFrom-Json -AsHashtable
  $trackedCases = @($tracked.cases | Where-Object { $_.id -cne 'migrate-legacy-etag' })
}

BeforeAll {
  $root = (Resolve-Path "$PSScriptRoot/../..").Path
  . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package
  . "$PSScriptRoot/FunctionalContext.ps1"
  $previous = Get-Variable DumplingsPreference -Scope Global -ErrorAction Ignore
  $preferences = $previous.Value
  function New-TestContext {
    $task = New-DecisionTestContext -Path (Join-Path $TestDrive ([guid]::NewGuid())) -Config @{ Skip = $false }
    $task.CurrentState = @{ Version = '8'; AmbientOnly = $true; Installer = @() }
    $task.LastState = @{ Version = '9'; AmbientOnly = $true; Installer = @() }
    $task.MessageEnabled = $true
    return $task
  }
  function Assert-Actions($decision, $effects) {
    $decision.NeedsMetadata | Should -Be ('Print' -cin $effects)
    $decision.ShouldWrite | Should -Be ('Write' -cin $effects)
    $decision.ShouldMessage | Should -Be ('Message' -cin $effects)
    $decision.ShouldSubmit | Should -Be ('Submit' -cin $effects)
    $decision.Completed | Should -BeFalse
  }
  function Assert-NoEffects($task) {
    $task.Effects.Count | Should -Be 0
    $task.Logs.Count | Should -Be 0
    $task.InstallerFiles.Count | Should -Be 0
    $task.InstallerFileEvidence.Count | Should -Be 0
    $task.InstallerSignatureRecords.Count | Should -Be 0
    $task.MessageEnabled | Should -BeTrue
    $task.CurrentState.Version | Should -BeExactly '8'
    $task.LastState.Version | Should -BeExactly '9'
    $task.Status.ToArray() | Should -Be @('New')
    @(Get-ChildItem -LiteralPath $task.Path).Name | Should -Be 'Script.ps1'
  }
}
AfterAll {
  if ($previous) { $Global:DumplingsPreference = $preferences }
  else { Remove-Variable DumplingsPreference -Scope Global -ErrorAction Ignore }
}

Describe 'Public ordinary task decision' -Tag Unit, Offline {
  BeforeAll {
    $fixture = Get-Content -Raw "$PSScriptRoot/ordinary.v1.json" | ConvertFrom-Json -AsHashtable
  }
  BeforeEach {
    $Global:DumplingsPreference = @{}
    $task = New-TestContext
    Mock Get-PackageTaskInstallerUpdate -ModuleName TaskUpdate { throw 'Unexpected tracking check' }
    Mock Invoke-HttpInstallerHeaderProbe -ModuleName InstallerTracking { throw 'Unexpected ordinary probe' }
    Mock Invoke-HttpInstallerDownload -ModuleName InstallerTracking { throw 'Unexpected ordinary download' }
  }
  AfterEach {
    $task.ArtifactOwner.Dispose()
    Should -Invoke Get-PackageTaskInstallerUpdate -ModuleName TaskUpdate -Exactly -Times 0
    Should -Invoke Invoke-HttpInstallerHeaderProbe -ModuleName InstallerTracking -Exactly -Times 0
    Should -Invoke Invoke-HttpInstallerDownload -ModuleName InstallerTracking -Exactly -Times 0
  }
  It 'loads one public command through the selected task plugins' {
    Get-Module PackageModule | Should -BeNullOrEmpty
    $commands = @(Get-Command Get-DumplingsTaskUpdate -All)
    $commands.Count | Should -Be 1
    $commands[0].ModuleName | Should -BeExactly 'TaskUpdate'
    $commands[0].ParameterSets.Count | Should -Be 2
  }
  It 'replays <id> with explicit snapshots' -ForEach $ordinary.cases {
    $candidate = @{
      Version   = $fixture.release.tag_name.TrimStart('v')
      Installer = @($fixture.release.assets | ForEach-Object { @{ InstallerUrl = $_.browser_download_url } })
    }
    $prior = if ($null -ne $last) { @{ Version = $last.version; Installer = @($last.urls | ForEach-Object { @{ InstallerUrl = $_ } }) } }
    $task.Config.CheckVersionOnly = [bool]$checkVersionOnly
    $Global:DumplingsPreference.Force = [bool]$force
    $decision = Get-DumplingsTaskUpdate -Context $task -CurrentState $candidate -LastState $prior
    ($decision.StatusFlags -join '|') | Should -BeExactly $expected.status
    $outcome = if ($force) { 'Forced' } elseif ($expected.status) { ($expected.status -split '\|')[0] } else { 'Unchanged' }
    $decision.Outcome | Should -BeExactly $outcome
    $decision.Accepted | Should -Be ($outcome -ne 'Rollbacked')
    Assert-Actions $decision $expected.effects
    @($decision.Diagnostics | Where-Object { $_.StartsWith('[Installer #') }) -join "`n" | Should -BeExactly ($expected.sourceWarnings -join "`n")
    (Test-ObjectValueEqual $decision.CandidateState $candidate) | Should -BeTrue
    $decision.CandidateState.Installer[0].InstallerUrl = 'changed-after-check'
    $candidate.Installer[0].InstallerUrl | Should -BeExactly $fixture.release.assets[0].browser_download_url
    Assert-NoEffects $task
  }
  It 'rejects <id> before any effects' -ForEach $ordinary.validation {
    { Get-DumplingsTaskUpdate -Context $task -CurrentState $candidate } | Should -Throw -ExpectedMessage "*$errorMessage"
    Assert-NoEffects $task
  }
  It 'defaults to context snapshots and records only the most recent decision' {
    $first = Get-DumplingsTaskUpdate -Context $task
    $first.Outcome | Should -BeExactly 'Rollbacked'
    $second = Get-DumplingsTaskUpdate -Context $task -LastState $null
    $second.Outcome | Should -BeExactly 'New'
    [object]::ReferenceEquals($task.PendingTaskUpdate, $second) | Should -BeTrue
    [object]::ReferenceEquals($task.PendingTaskUpdate, $first) | Should -BeFalse
    $other = New-TestContext
    try { $other.PendingTaskUpdate | Should -BeNullOrEmpty } finally { $other.ArtifactOwner.Dispose() }
  }
  It 'records an ordinary check immediately without adopting state or notifying twice' {
    $decision = Get-DumplingsTaskUpdate -Context $task -CurrentState @{ Version = '2'; Installer = @() } -LastState @{ Version = '3'; Installer = @() } -RecordCheck
    $task.Status.ToArray() | Should -Be @('Rollbacked')
    $task.Logs.Count | Should -Be 1
    $task.Logs[0] | Should -Match 'Rollbacked:'
    $task.CurrentState.Version | Should -BeExactly '8'
    $task.MessageEnabled | Should -BeTrue
    $task.Effects.Count | Should -Be 0
    Complete-DumplingsTaskUpdate -Context $task -Update $decision
    $task.Logs.Count | Should -Be 1
    $task.Effects.Count | Should -Be 0
  }
  It 'lets explicit false switches override the task config and runner preference' {
    $Global:DumplingsPreference.Force = $true
    $task.Config.CheckVersionOnly = $true
    $argsForCheck = @{ Context = $task; LastState = @{ Version = '8'; Installer = @() }; CurrentState = @{ Version = '8'; Installer = @(@{}) } }
    (Get-DumplingsTaskUpdate @argsForCheck -Force:$false).Outcome | Should -BeExactly 'Unchanged'
    { Get-DumplingsTaskUpdate @argsForCheck -CheckVersionOnly:$false } | Should -Throw '*does not contain InstallerUrl'
  }
}

Describe 'Public tracked task decision' -Tag Unit, Offline {
  BeforeAll {
    $fixture = Get-Content -Raw "$PSScriptRoot/tracked.v1.json" | ConvertFrom-Json -AsHashtable
    function Read-ProductVersionFromExe($Path) {
      $io.Add('ReadVersion')
      [IO.File]::ReadAllText($Path).Split(':')[0]
    }
  }
  BeforeEach {
    $Global:DumplingsPreference = @{}
    $task = New-TestContext
    $io = [Collections.Generic.List[string]]::new()
    $path = Join-Path $TestDrive 'download.bin'
    $candidate = @{ Installer = @(@{ InstallerUrl = $fixture.baseline.Installer[0].InstallerUrl }); Locale = @() }
    $options = @{
      Validator = 'ETag'; Method = 'GET'; UserAgent = $fixture.userAgent
      ReadVersion = { param($Path) Read-ProductVersionFromExe -Path $Path }
    }
    Mock New-TempFile -ModuleName InstallerTracking { Join-Path $TestDrive 'download.bin' }
    Mock Invoke-HttpInstallerHeaderProbe -ModuleName InstallerTracking {
      $io.Add('Probe')
      $Method | Should -BeExactly 'GET'
      $UserAgent | Should -BeExactly $fixture.userAgent
      @{ StatusCode = 200; Headers = @{ ETag = $probeETag ?? $etag }; RequestUri = [string]$Uri }
    }
    Mock Invoke-HttpInstallerDownload -ModuleName InstallerTracking {
      $io.Add('Download')
      [IO.File]::WriteAllText($DestinationPath, $body)
      @{ DestinationPath = $DestinationPath; FinalUri = [string]$Uri; HttpStatusCode = 200; ResponseHeaders = "ETag: $etag" }
    }
    if (Get-Command Register-PackageTaskInstallerSignature -ErrorAction Ignore) {
      Mock Register-PackageTaskInstallerSignature -ModuleName InstallerTracking { throw 'Unexpected signature registration' }
    }
  }
  AfterEach { $task.ArtifactOwner.Dispose() }
  It 'replays <id> without applying the tracked decision' -ForEach $trackedCases {
    $prior = if ($null -ne $last) { $fixture[$last] }
    $before = Copy-Object $prior
    $discovery = Copy-Object $candidate
    try {
      $decision = Get-DumplingsTaskUpdate -Context $task -CurrentState $candidate -LastState $prior -InstallerTracking $options -Force:([bool]$force)
      $decision.Outcome | Should -BeExactly $expected.outcome
      $decision.Accepted | Should -Be $expected.accepted
      ($decision.StatusFlags -join '|') | Should -BeExactly ($expected.status -join '|')
      ($decision.Diagnostics -join "`n") | Should -BeExactly ($expected.warnings -join "`n")
      Assert-Actions $decision $expected.effects
      $io.ToArray() | Should -Be $expected.io
      $decision.Artifacts.Count | Should -Be 1
      $artifact = $decision.Artifacts[0]
      $artifact.Version | Should -BeExactly $body.Split(':')[0]
      $artifact.Sha256 | Should -BeExactly ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($body))))
      $record = $decision.CandidateState.InstallerTracking.Artifacts[$artifact.Key]
      $record.AcceptedValues | Should -Be $expected.acceptedValues
      $decision.CandidateState.Contains('ETag') | Should -BeFalse
      if ($expected.keepMetadata) {
        (Test-ObjectValueEqual $decision.CandidateState.Locale $prior.Locale) | Should -BeTrue
        (Test-ObjectValueEqual $decision.CandidateState.Installer $prior.Installer) | Should -BeTrue
      }
      $owned = $decision.Accepted -and 'Download' -cin $expected.io
      $decision.OwnedFiles.Count | Should -Be ([int]$owned)
      (Test-Path -LiteralPath $path) | Should -Be $owned
      if ($owned) {
        $decision.Files[$candidate.Installer[0].InstallerUrl] | Should -BeExactly $path
        $decision.FileEvidence[$path].Sha256 | Should -BeExactly $artifact.Sha256
      }
      (Test-ObjectValueEqual $before $prior) | Should -BeTrue
      (Test-ObjectValueEqual $discovery $candidate) | Should -BeTrue
      Assert-NoEffects $task
    } finally { $task.ArtifactOwner.Dispose() }
    Test-Path -LiteralPath $path | Should -BeFalse
  }
  It 'rejects a context without cleanup ownership before requesting any files' {
    $context = [pscustomobject]@{ Config = @{}; Status = @() }
    { Get-DumplingsTaskUpdate -Context $context -CurrentState $candidate -LastState $null -InstallerTracking $options } | Should -Throw '*cleanup*'
    Should -Invoke New-TempFile -ModuleName InstallerTracking -Times 0 -Exactly
    Should -Invoke Invoke-HttpInstallerDownload -ModuleName InstallerTracking -Times 0 -Exactly
    Test-Path -LiteralPath $path | Should -BeFalse
  }
  It 'cleans accepted files if decision registration fails' {
    $body = '2.0:owned'
    $etag = '"owned"'
    Mock Add-Member -ModuleName TaskUpdate -ParameterFilter { $NotePropertyMembers } {
      Microsoft.PowerShell.Utility\Add-Member -InputObject $InputObject -NotePropertyMembers $NotePropertyMembers -Force
    }
    Mock Add-Member -ModuleName TaskUpdate -ParameterFilter { $NotePropertyName -eq 'PendingTaskUpdate' } { throw 'registration failed' }
    { Get-DumplingsTaskUpdate -Context $task -CurrentState $candidate -LastState $null -InstallerTracking $options } | Should -Throw '*registration failed*'
    $io.ToArray() | Should -Be @('Download', 'ReadVersion')
    Test-Path -LiteralPath $path | Should -BeFalse
    $task.ArtifactOwner.OwnedTrackingFiles.Count | Should -Be 0
  }
  It 'accepts a lower tracked version only with the rollback policy enabled' {
    $body = '1.0:c'
    $etag = '"c"'
    $options.AllowRollback = $true
    try {
      $decision = Get-DumplingsTaskUpdate -Context $task -CurrentState $candidate -LastState $fixture.baseline -InstallerTracking $options
      $decision.Outcome | Should -BeExactly 'Rollbacked'
      $decision.Accepted | Should -BeTrue
      $decision.StatusFlags | Should -Be @('Rollbacked')
      Assert-Actions $decision @('Print', 'Write', 'Message', 'Submit')
      Assert-NoEffects $task
    } finally { $task.ArtifactOwner.Dispose() }
    Test-Path -LiteralPath $path | Should -BeFalse
  }
  It 'keeps the original disposal policy for a <kind> callback file' -ForEach @(
    @{ kind = 'borrowed'; registered = $false }, @{ kind = 'task-owned'; registered = $true }
  ) {
    $borrowed = Join-Path $TestDrive 'borrowed.bin'
    [IO.File]::WriteAllText($borrowed, '2.0:borrowed')
    if ($registered) { $task.InstallerFiles['prior'] = $borrowed }
    $options.RequestKey = 'borrow'
    $options.Download = {
      param($Uri, $DestinationPath)
      $null = $Uri
      [IO.File]::WriteAllText($DestinationPath, 'unused')
      @{ Path = $borrowed }
    }.GetNewClosure()
    $decision = Get-DumplingsTaskUpdate -Context $task -CurrentState $candidate -LastState $null -InstallerTracking $options
    $decision.Artifacts[0].Path | Should -BeExactly $borrowed
    $decision.OwnedFiles.Count | Should -Be 0
    $task.ArtifactOwner.BorrowedTrackingFiles.Count | Should -Be 0
    Test-Path -LiteralPath $path | Should -BeFalse
    $task.ArtifactOwner.Dispose()
    (Test-Path -LiteralPath $borrowed) | Should -Be (-not $registered)
    if (-not $registered) { [IO.File]::ReadAllText($borrowed) | Should -BeExactly '2.0:borrowed' }
  }
}
