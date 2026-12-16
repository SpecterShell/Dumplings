#Requires -Version 7.6
BeforeDiscovery {
  $replays = foreach ($policy in 'ordinary', 'tracked') {
    $fixture = Get-Content -Raw "$PSScriptRoot/$policy.v1.json" | ConvertFrom-Json -AsHashtable
    foreach ($case in $fixture.cases) {
      if ($case.id -ceq 'migrate-legacy-etag') { continue }
      @{ policy = $policy; id = $case.id; vector = $case }
    }
  }
}

Describe 'Complete-DumplingsTaskUpdate' -Tag Unit, Offline {
  BeforeAll {
    $root = (Resolve-Path "$PSScriptRoot/../..").Path
    . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package
    . "$PSScriptRoot/FunctionalContext.ps1"
    $ordinary = Get-Content -Raw "$PSScriptRoot/ordinary.v1.json" | ConvertFrom-Json -AsHashtable
    $tracked = Get-Content -Raw "$PSScriptRoot/tracked.v1.json" | ConvertFrom-Json -AsHashtable
    function New-CompletionContext {
      $context = New-DecisionTestContext -Path (Join-Path $TestDrive ([guid]::NewGuid())) -Config @{ Skip = $false }
      $context.CurrentState = @{ Version = 'ambient'; Locale = @(); Installer = @() }
      $context.LastState = @{ Version = 'prior ambient'; Locale = @(); Installer = @() }
      return $context
    }
    function Read-ProductVersionFromExe($Path) { [IO.File]::ReadAllText($Path).Split(':')[0] }
    function Get-OrdinaryDecision($Context) {
      Get-DumplingsTaskUpdate -Context $Context -CurrentState $candidate -LastState $prior -Force:$false
    }
  }
  BeforeEach {
    $task = New-CompletionContext
    $candidate = @{ Version = '2.0'; Installer = @($ordinary.release.assets | ForEach-Object { @{ InstallerUrl = $_.browser_download_url } }); Locale = @() }
    $prior = @{ Version = '1.0'; Installer = @(); Locale = @() }
    $options = @{
      Validator = 'ETag'; Method = 'GET'; UserAgent = $tracked.userAgent
      ReadVersion = { param($Path) Read-ProductVersionFromExe -Path $Path }
    }
    Mock Show-DumplingsTaskState -ModuleName TaskUpdate {
      $Context.PrintedReleaseTime = $Context.CurrentState.ReleaseTime
      $Context.Effects.Add('Print')
    }
    Mock Write-DumplingsTaskState -ModuleName TaskUpdate { $Context.Effects.Add('Write') }
    Mock Send-DumplingsTaskMessage -ModuleName TaskUpdate { $Context.Effects.Add('Message') }
    Mock Submit-DumplingsTaskManifest -ModuleName TaskUpdate { $Context.Effects.Add('Submit') }
    Mock New-TempFile -ModuleName InstallerTracking { Join-Path $TestDrive 'download.bin' }
    Mock Invoke-HttpInstallerHeaderProbe -ModuleName InstallerTracking {
      @{ StatusCode = 200; Headers = @{ ETag = $vector.probeETag ?? $vector.etag }; RequestUri = [string]$Uri }
    }
    Mock Invoke-HttpInstallerDownload -ModuleName InstallerTracking {
      [IO.File]::WriteAllText($DestinationPath, $vector.body)
      @{ DestinationPath = $DestinationPath; FinalUri = [string]$Uri; HttpStatusCode = 200; ResponseHeaders = "ETag: $($vector.etag)" }
    }
    if (Get-Command Register-PackageTaskCachedInstallerSignature -ErrorAction Ignore) {
      Mock Register-PackageTaskCachedInstallerSignature -ModuleName TaskUpdate {
        $Task.Effects.Count | Should -Be 0 -Because 'signer observation must precede printing or publishing'
      }
    }
  }
  AfterEach { $task.ArtifactOwner.Dispose() }

  It 'dispatches <policy>/<id> exactly once' -ForEach $replays {
    $expected = $vector.expected
    if ($policy -eq 'ordinary') {
      $prior = if ($vector.last) { @{ Version = $vector.last.version; Installer = @($vector.last.urls | ForEach-Object { @{ InstallerUrl = $_ } }) } }
      $decision = Get-DumplingsTaskUpdate -Context $task -CurrentState $candidate -LastState $prior -Force:([bool]$vector.force) -CheckVersionOnly:([bool]$vector.checkVersionOnly)
      $flags = $expected.status
      $accepted = $flags -ne 'Rollbacked'
    } else {
      $prior = if ($vector.last) { $tracked[$vector.last] }
      $candidate = @{ Installer = @(@{ InstallerUrl = $tracked.baseline.Installer[0].InstallerUrl }); Locale = @() }
      $decision = Get-DumplingsTaskUpdate -Context $task -CurrentState $candidate -LastState $prior -Force:([bool]$vector.force) -InstallerTracking $options
      $flags = $expected.status -join '|'
      $accepted = $expected.accepted
    }
    if ($decision.NeedsMetadata) { $decision.CandidateState.ReleaseTime = $ordinary.release.published_at }
    $task.Effects.Count | Should -Be 0
    Complete-DumplingsTaskUpdate -Context $task -Update $decision
    $decision.Completed | Should -BeTrue
    $decision.Accepted | Should -Be $accepted
    ($task.Status -join '|') | Should -BeExactly $flags
    ($task.Effects -join '|') | Should -BeExactly ($expected.effects -join '|')
    if ($decision.NeedsMetadata) { $task.PrintedReleaseTime | Should -Be $ordinary.release.published_at }
    if ($accepted) {
      (Test-ObjectValueEqual $task.CurrentState $decision.CandidateState) | Should -BeTrue
      [object]::ReferenceEquals($task.CurrentState, $decision.CandidateState) | Should -BeFalse
      if ($prior) {
        (Test-ObjectValueEqual $task.LastState $prior) | Should -BeTrue
        [object]::ReferenceEquals($task.LastState, $decision.LastState) | Should -BeFalse
      } else { $task.LastState.Version | Should -BeNullOrEmpty }
      foreach ($url in $decision.Files.Keys) {
        $file = $decision.Files[$url]
        $task.InstallerFiles[$url] | Should -BeExactly $file
        $task.InstallerFileEvidence[$file].Sha256 | Should -BeExactly $decision.FileEvidence[$file].Sha256
        Test-Path -LiteralPath $file | Should -BeTrue
      }
    } else {
      $task.CurrentState.Version | Should -BeExactly 'ambient'
      $task.LastState.Version | Should -BeExactly 'prior ambient'
      $task.InstallerFiles.Count | Should -Be 0
    }
    Complete-DumplingsTaskUpdate -Context $task -Update $decision
    ($task.Effects -join '|') | Should -BeExactly ($expected.effects -join '|')
  }

  It 'rejects foreign and superseded decisions without consuming the latest decision' {
    $other = New-CompletionContext
    $stale = Get-OrdinaryDecision $task
    $current = Get-OrdinaryDecision $task
    try { $foreign = Get-OrdinaryDecision $other } finally { $other.ArtifactOwner.Dispose() }
    foreach ($invalid in $stale, $foreign) {
      { Complete-DumplingsTaskUpdate -Context $task -Update $invalid } | Should -Throw
      $invalid.Completed | Should -BeFalse
    }
    $task.CurrentState.Version | Should -BeExactly 'ambient'
    $task.Effects.Count | Should -Be 0
    $other.Effects.Count | Should -Be 0
    Complete-DumplingsTaskUpdate -Context $task -Update $current
    $task.Effects.ToArray() | Should -Be @('Print', 'Write', 'Message', 'Submit')
  }

  It 'does not retry a partially failed submission or replay its earlier effects' {
    Mock Submit-DumplingsTaskManifest -ModuleName TaskUpdate {
      $Context.Effects.Add('Submit')
      throw 'synthetic submission failure'
    }
    $decision = Get-OrdinaryDecision $task
    { Complete-DumplingsTaskUpdate -Context $task -Update $decision } | Should -Throw '*synthetic submission failure*'
    $decision.Completed | Should -BeTrue
    Complete-DumplingsTaskUpdate -Context $task -Update $decision
    $task.Effects.ToArray() | Should -Be @('Print', 'Write', 'Message', 'Submit')
  }

  It 'keeps a replacement callback path borrowed and releases the displaced task-owned file' {
    $url = $candidate.Installer[0].InstallerUrl
    $candidate.Installer = @(@{ InstallerUrl = $url })
    $old = Join-Path $TestDrive 'owned-before-check.bin'
    $borrowed = Join-Path $TestDrive 'external.bin'
    [IO.File]::WriteAllText($old, 'previous')
    [IO.File]::WriteAllText($borrowed, '2.0:borrowed')
    $task.InstallerFiles[$url] = $old
    $options.RequestKey = 'borrowed-replacement'
    $options.Download = { @{ Path = $borrowed } }.GetNewClosure()
    $update = Get-DumplingsTaskUpdate -Context $task -CurrentState $candidate -LastState $null -InstallerTracking $options -Force:$false
    $task.InstallerFiles[$url] | Should -BeExactly $old
    Complete-DumplingsTaskUpdate -Context $task -Update $update
    $task.InstallerFiles[$url] | Should -BeExactly $borrowed
    $task.ArtifactOwner.Dispose()
    Test-Path -LiteralPath $old | Should -BeFalse
    [IO.File]::ReadAllText($borrowed) | Should -BeExactly '2.0:borrowed'
  }

  It 'requires checked tracking evidence in a replacement snapshot but permits enrichment' {
    $vector = $tracked.cases.Where({ $_.id -eq 'new' })[0]
    $candidate = @{ Installer = @(@{ InstallerUrl = $tracked.baseline.Installer[0].InstallerUrl }); Locale = @() }
    $decision = Get-DumplingsTaskUpdate -Context $task -CurrentState $candidate -LastState $null -InstallerTracking $options -Force:$false
    $enriched = Copy-Object $decision.CandidateState
    $enriched.ReleaseTime = $ordinary.release.published_at

    $missingTracking = Copy-Object $enriched
    $missingTracking.Remove('InstallerTracking')
    { Complete-DumplingsTaskUpdate -Context $task -Update $decision -CurrentState $missingTracking } | Should -Throw '*tracking record*'
    $decision.Completed | Should -BeFalse

    $changedHash = Copy-Object $enriched
    $changedHash.Installer[0].InstallerSha256 = '0' * 64
    { Complete-DumplingsTaskUpdate -Context $task -Update $decision -CurrentState $changedHash } | Should -Throw '*installer hashes*'
    $decision.Completed | Should -BeFalse
    $task.Effects.Count | Should -Be 0
    $task.CurrentState.Version | Should -BeExactly 'ambient'

    Complete-DumplingsTaskUpdate -Context $task -Update $decision -CurrentState $enriched
    $decision.Completed | Should -BeTrue
    (Test-ObjectValueEqual $task.CurrentState $enriched) | Should -BeTrue
    $task.PrintedReleaseTime | Should -Be $enriched.ReleaseTime
    $task.Effects.ToArray() | Should -Be $vector.expected.effects
  }

  It 'rejects in-place edits to checked installer hashes and nested tracking evidence' {
    $vector = $tracked.cases.Where({ $_.id -eq 'new' })[0]
    $candidate = @{ Installer = @(@{ InstallerUrl = $tracked.baseline.Installer[0].InstallerUrl }); Locale = @() }
    $decision = Get-DumplingsTaskUpdate -Context $task -CurrentState $candidate -LastState $null -InstallerTracking $options -Force:$false
    $checked = $decision.CandidateState
    $installer = $checked.Installer[0]
    $record = $checked.InstallerTracking.Artifacts[$decision.Artifacts[0].Key]

    $sha256 = $installer.InstallerSha256
    $installer.InstallerSha256 = '0' * 64
    { Complete-DumplingsTaskUpdate -Context $task -Update $decision } | Should -Throw '*installer hashes*'
    $installer.InstallerSha256 = $sha256

    $validator = $record.AcceptedValues[0]
    $record.AcceptedValues[0] = 'changed after check'
    { Complete-DumplingsTaskUpdate -Context $task -Update $decision } | Should -Throw '*tracking record*'
    $replacement = Copy-Object $checked
    { Complete-DumplingsTaskUpdate -Context $task -Update $decision -CurrentState $replacement } | Should -Throw '*tracking record*'
    $decision.Completed | Should -BeFalse
    $task.Effects.Count | Should -Be 0
    $task.InstallerFiles.Count | Should -Be 0
    $task.CurrentState.Version | Should -BeExactly 'ambient'

    $record.AcceptedValues[0] = $validator
    $checked.ReleaseTime = $ordinary.release.published_at
    Complete-DumplingsTaskUpdate -Context $task -Update $decision
    $decision.Completed | Should -BeTrue
    $task.PrintedReleaseTime | Should -Be $checked.ReleaseTime
    $task.Effects.ToArray() | Should -Be $vector.expected.effects
  }

  It 'accepts metadata enrichment but rejects a new version or reordered installer URLs' {
    $decision = Get-OrdinaryDecision $task
    $enriched = Copy-Object $decision.CandidateState
    $enriched.Version = '3.0'
    { Complete-DumplingsTaskUpdate -Context $task -Update $decision -CurrentState $enriched } | Should -Throw
    $enriched.Version = $candidate.Version
    [array]::Reverse($enriched.Installer)
    { Complete-DumplingsTaskUpdate -Context $task -Update $decision -CurrentState $enriched } | Should -Throw
    $decision.Completed | Should -BeFalse
    $task.Effects.Count | Should -Be 0
    [array]::Reverse($enriched.Installer)
    $enriched.ReleaseTime = $ordinary.release.published_at
    Complete-DumplingsTaskUpdate -Context $task -Update $decision -CurrentState $enriched
    $task.PrintedReleaseTime | Should -Be $enriched.ReleaseTime
    $enriched.Installer[0].InstallerUrl = 'changed after completion'
    $task.CurrentState.Installer[0].InstallerUrl | Should -BeExactly $candidate.Installer[0].InstallerUrl
  }
}
