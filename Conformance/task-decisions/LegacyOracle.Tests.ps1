#Requires -Version 7.6
BeforeDiscovery {
  $ordinary = Get-Content -Raw -LiteralPath "$PSScriptRoot/ordinary.v1.json" | ConvertFrom-Json -AsHashtable
  $tracked = Get-Content -Raw -LiteralPath "$PSScriptRoot/tracked.v1.json" | ConvertFrom-Json -AsHashtable
}

BeforeAll {
  $root = (Resolve-Path "$PSScriptRoot/../..").Path
  . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package
  # Only the historical oracle loads the class API. Public command replays use the task factory.
  . "$root/Modules/Dumplings.Plugins/Tests/Support/LegacyTaskModels/Import.ps1"
  . "$PSScriptRoot/RecordingTask.ps1"
  $savedPreference = Get-Variable DumplingsPreference -Scope Global -ErrorAction Ignore
  $previousPreference = $savedPreference.Value

  function New-ReplayTask($Name, $Last, $Config) {
    $dir = (New-Item -ItemType Directory -Path (Join-Path $TestDrive ([guid]::NewGuid()))).FullName
    Copy-Item -LiteralPath "$root/Conformance/task-migrations/legacy/$Name/Script.ps1" -Destination $dir
    if ($null -ne $Last) {
      $Last | ConvertTo-Yaml -OutFile (Join-Path $dir 'State.yaml')
    }
    [DecisionReplayTask]::new(@{ Name = $Name; Path = $dir; Config = $Config })
  }

  function Assert-Sequence($Actual, $Expected) {
    $Actual.Count | Should -Be $Expected.Count
    for ($i = 0; $i -lt $Expected.Count; $i++) { $Actual[$i] | Should -BeExactly $Expected[$i] }
  }

  # Run the unmodified task script with its usual receiver and the test's IO doubles.
  function Invoke-ReplayTask($this) { & $this.ScriptPath }
}

AfterAll {
  if ($savedPreference) { $Global:DumplingsPreference = $previousPreference }
  else { Remove-Variable DumplingsPreference -Scope Global -ErrorAction Ignore }
}

Describe 'Ordinary PackageTask.Check and Prism switch' {
  BeforeAll {
    $fixture = Get-Content -Raw -LiteralPath "$PSScriptRoot/ordinary.v1.json" | ConvertFrom-Json -AsHashtable
    function Invoke-GitHubApi {
      param($Uri)
      $Uri | Should -BeExactly 'https://api.github.com/repos/qyzhg/prism/releases/latest'
      $fixture.release
    }
  }
  BeforeEach {
    $Global:DumplingsPreference = @{}
    Mock Invoke-WinGetInstallerDownload { throw 'Unexpected ordinary installer download' }
    Mock Get-WinGetWinINetResponseHeader { throw 'Unexpected ordinary installer probe' }
  }
  AfterEach {
    Should -Invoke Invoke-WinGetInstallerDownload -Times 0 -Exactly
    Should -Invoke Get-WinGetWinINetResponseHeader -Times 0 -Exactly
  }

  It 'replays <id>' -ForEach $ordinary.cases {
    $prior = if ($last) {
      @{ Version = $last.version; Installer = @($last.urls | ForEach-Object { @{ InstallerUrl = $_ } }); Locale = @() }
    }
    $Global:DumplingsPreference.Force = [bool]$force
    $task = New-ReplayTask -Name $fixture.task -Last $prior -Config @{ CheckVersionOnly = [bool]$checkVersionOnly }
    Invoke-ReplayTask $task
    Assert-Sequence $task.CheckReturns @($expected.status)
    $flags = @($expected.status -split '\|' | Where-Object { $_ })
    Assert-Sequence $task.Status $flags
    Assert-Sequence $task.Effects $expected.effects
    $sourceWarnings = @($task.Warnings | Where-Object { $_.StartsWith('[Installer #') })
    Assert-Sequence $sourceWarnings $expected.sourceWarnings
    ($null -ne $task.PrintedReleaseTime) | Should -Be $expected.enriched
    if ($expected.enriched) {
      $task.PrintedReleaseTime | Should -Be $fixture.release.published_at
      $task.CurrentState.Locale[0].Value | Should -BeExactly $fixture.release.html_url
    }
  }

  It 'rejects <id> before any effect' -ForEach $ordinary.validation {
    $task = New-ReplayTask -Name $fixture.task -Last $null -Config @{ Skip = $false }
    $task.CurrentState = $candidate
    { $task.Check() } | Should -Throw -ExpectedMessage "*$errorMessage*"
    $task.Effects.Count | Should -Be 0
  }
}

Describe 'Tracked ABC.PowerExtension check and completion' {
  BeforeAll {
    $fixture = Get-Content -Raw -LiteralPath "$PSScriptRoot/tracked.v1.json" | ConvertFrom-Json -AsHashtable
    function Read-ProductVersionFromExe {
      param($Path)
      $io.Add('ReadVersion')
      [IO.File]::ReadAllText($Path).Split(':')[0]
    }
  }
  BeforeEach {
    $Global:DumplingsPreference = @{}
    $io = [Collections.Generic.List[string]]::new()
    Mock New-TempFile -ModuleName InstallerTracking { Join-Path $TestDrive 'artifact.bin' }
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
    # Signing is separate from the update decision and can consult OS trust services.
    if (Get-Command Register-PackageTaskInstallerSignature -ErrorAction Ignore) {
      Mock Register-PackageTaskInstallerSignature -ModuleName InstallerTracking {}
    }
  }

  It 'replays <id> against the frozen prior state' -ForEach $tracked.cases {
    $prior = if ($null -ne $last) { $fixture[$last] }
    $WinGetUserAgent = $fixture.userAgent
    $Global:DumplingsPreference.Force = [bool]$force
    $task = New-ReplayTask -Name $fixture.task -Last $prior -Config @{ Skip = $false }
    $before = Copy-Object $task.LastState
    try {
      Invoke-ReplayTask $task
      $result = $task.Decision
      $task.EffectsBeforeCompletion | Should -Be 0
      $result.Completed | Should -BeTrue
      $result.Outcome | Should -BeExactly $expected.outcome
      $result.Accepted | Should -Be $expected.accepted
      $result.NeedsMetadata | Should -Be ('Print' -cin $expected.effects)
      $result.ShouldWrite | Should -Be ('Write' -cin $expected.effects)
      $result.ShouldMessage | Should -Be ('Message' -cin $expected.effects)
      $result.ShouldSubmit | Should -Be ('Submit' -cin $expected.effects)
      Assert-Sequence $task.Status $expected.status
      Assert-Sequence $task.Effects $expected.effects
      Assert-Sequence $io $expected.io
      Assert-Sequence $result.Warnings $expected.warnings
      $result.Artifacts.Count | Should -Be 1
      $artifact = $result.Artifacts[0]
      $record = $result.CandidateState.InstallerTracking.Artifacts[$artifact.Key]
      Assert-Sequence $record.AcceptedValues $expected.acceptedValues
      $artifact.Downloaded | Should -Be ('Download' -cin $expected.io)
      $artifact.Version | Should -BeExactly $body.Split(':')[0]
      $artifact.Sha256 | Should -BeExactly ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($body))))
      (Test-ObjectValueEqual $before $task.LastState) | Should -BeTrue
      if ($result.Accepted) {
        (Test-ObjectValueEqual $task.CurrentState $result.CandidateState) | Should -BeTrue
        $task.CurrentState.Contains('ETag') | Should -BeFalse
      }
      if ($expected.keepMetadata) {
        (Test-ObjectValueEqual $before.Locale $task.CurrentState.Locale) | Should -BeTrue
        (Test-ObjectValueEqual $before.Installer $task.CurrentState.Installer) | Should -BeTrue
      }
      if (-not $result.Accepted) {
        $task.CurrentState.Version | Should -BeNullOrEmpty
        $task.InstallerFiles.Count | Should -Be 0
        Test-Path -LiteralPath $artifact.Path | Should -BeFalse
      }
      $other = New-ReplayTask -Name $fixture.task -Last $null -Config @{ Skip = $false }
      { $other.CompleteInstallerUpdates($result) } | Should -Throw -ExpectedMessage $fixture.completion.foreignError
      $other.Effects.Count | Should -Be 0
      $task.CompleteInstallerUpdates($result)
      Assert-Sequence $task.Effects ($expected.effects + $fixture.completion.repeatEffects)
    } finally { $task.Dispose() }
    Test-Path (Join-Path $TestDrive 'artifact.bin') | Should -BeFalse
  }

  It 'translates per-installer LegacyState baselines for multi-installer pre-tracking state without turning unchanged bytes into Rebuilt' {
    $url = 'https://example.invalid/AccountReset.zip'
    $payloadBytes = '2.0:same-bytes'
    $sha = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($payloadBytes)))
    $prior = [ordered]@{
      Version   = '2.0'
      ETag      = @('"same-etag"')
      Installer = @(
        [ordered]@{ Architecture = 'x86'; InstallerUrl = $url; InstallerSha256 = $sha }
        [ordered]@{ Architecture = 'x64'; InstallerUrl = $url; InstallerSha256 = $sha }
      )
      Locale    = @([ordered]@{ Locale = 'en-US'; Key = 'ReleaseNotes'; Value = 'Keep notes' })
    }
    Mock Invoke-HttpInstallerHeaderProbe -ModuleName InstallerTracking {
      @{ StatusCode = 200; Headers = @{ ETag = '"same-etag"' }; RequestUri = [string]$Uri }
    }
    Mock Invoke-HttpInstallerDownload -ModuleName InstallerTracking {
      [IO.File]::WriteAllText($DestinationPath, $payloadBytes)
      @{ DestinationPath = $DestinationPath; FinalUri = [string]$Uri; HttpStatusCode = 200; ResponseHeaders = 'ETag: "same-etag"' }
    }
    $cjwDir = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
    $null = New-Item -Path $cjwDir -ItemType Directory -Force
    Set-Content -LiteralPath (Join-Path $cjwDir 'Script.ps1') -Value ''
    $prior | ConvertTo-Yaml -OutFile (Join-Path $cjwDir 'State.yaml')
    $task = [PackageTask]::new(@{ Name = 'Cjwdev.ADAccountResetTool'; Path = $cjwDir; Config = @{ Skip = $false } })
    try {
      $task.CurrentState.Installer += [ordered]@{ Architecture = 'x86'; InstallerUrl = $url }
      $task.CurrentState.Installer += [ordered]@{ Architecture = 'x64'; InstallerUrl = $url }
      $res = $task.CheckInstallerUpdates(@{
          Validator   = 'ETag'
          ReadVersion = { param($Path) '2.0' }
          Installers  = @(
            @{ InstallerIndex = 0; LegacyState = @{ ValidatorField = 'ETag'; InstallerIndex = 0 } }
            @{ InstallerIndex = 1; LegacyState = @{ ValidatorField = 'ETag'; InstallerIndex = 1 } }
          )
        })
      $res.Outcome | Should -BeExactly 'EvidenceChanged'
      $res.ShouldSubmit | Should -BeFalse
      $res.CandidateState.Contains('ETag') | Should -BeFalse
      $res.CandidateState.InstallerTracking.Artifacts.Count | Should -Be 2
      $res.CandidateState.Locale[0].Value | Should -BeExactly 'Keep notes'
    } finally { $task.Dispose() }
  }
}
