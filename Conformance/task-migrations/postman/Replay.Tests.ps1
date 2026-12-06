#Requires -Version 7.4
# SPDX-License-Identifier: MIT

Describe 'Postman offline dry run (<Package>)' -Tag Offline -Skip:(-not $IsWindows) -ForEach @(
  @{ Package = 'Postman.Postman'; Architecture = 'x64'; Platform = 'windows_64' }
  @{ Package = 'Postman.Postman.arm64'; Architecture = 'arm64'; Platform = 'windows_arm64' }
) {
  BeforeAll {
    $root = [IO.Path]::GetFullPath("$PSScriptRoot/../../..")
    Import-Module PowerHTML, powershell-yaml -ErrorAction Stop
    Import-Module "$root/Core/Libraries/Logging.psm1" -Global
    . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package
    $submissionModule = (Get-Command Send-WinGetManifest -ErrorAction Stop).Module
    $savedTokenUsername = & $submissionModule {
      $Script:GitHubTokenUsername
      $Script:GitHubTokenUsername = $null
    }
    $saved = @{}
    foreach ($name in 'DumplingsPreference', 'DumplingsStorage', 'DumplingsOutput', 'DumplingsCache') {
      $variable = Get-Variable -Name $name -Scope Global -ErrorAction Ignore
      if ($variable) { $saved[$name] = $variable.Value }
    }
    $source = "$root/Tasks/$Package"
    $releaseTime = [datetimeoffset]'2026-12-02T01:15:00+02:00'
    $notes = 'Improves request history.'
    $installerBytes = 'Synthetic Postman installer bytes'
    $reference = (Get-Content "$root/Conformance/task-state/explicit-state.v1.json" -Raw | ConvertFrom-Json -AsHashtable).referenceManifest

    function Get-PostmanResponseFixture ($Version, $NotesJson = '{"Release Notes":"Improves **request history**."}') {
      [pscustomobject]@{
        version  = $Version
        url      = "https://downloads.example.invalid/Postman/$Version/$Platform.exe"
        pub_date = $releaseTime
        notes    = $NotesJson
      }
    }

    function Invoke-RestMethod {
      [CmdletBinding()]
      param ([uri]$Uri, [string]$Method, [Collections.IDictionary]$Body, [string]$StatusCodeVariable)
      $Uri.AbsoluteUri | Should -BeExactly 'https://dl.pstmn.io/update/status'
      $Method | Should -BeExactly 'Get'
      ($Body.Keys | Sort-Object) -join ',' | Should -BeExactly 'channel,currentVersion,platform'
      $Body.channel | Should -BeExactly 'stable'
      $Body.platform | Should -BeExactly $Platform
      $calls.Add($Body.currentVersion)
      if (!$responses.ContainsKey($Body.currentVersion)) { throw "Unexpected Postman cursor: $($Body.currentVersion)" }
      $result = $responses[$Body.currentVersion]
      Set-Variable -Name $StatusCodeVariable -Scope 1 -Value ($null -eq $result ? 204 : 200)
      return $result
    }

    function Invoke-PostmanFixturePoll ($Directory) {
      $context = New-DumplingsPackageTaskContext -Properties @{ Name = $Package; Path = $Directory }
      try { & $context.ScriptPath -Context $context }
      finally { $context.ArtifactOwner.Dispose() }
    }
  }

  BeforeEach {
    $calls = [Collections.Generic.List[string]]::new()
    $responses = @{}
  }

  AfterAll {
    & $submissionModule { param ($Username) $Script:GitHubTokenUsername = $Username } $savedTokenUsername
    foreach ($name in 'DumplingsPreference', 'DumplingsStorage', 'DumplingsOutput', 'DumplingsCache') {
      if ($saved.ContainsKey($name)) { Set-Variable -Name $name -Scope Global -Value $saved[$name] }
      else { Remove-Variable -Name $name -Scope Global -ErrorAction Ignore }
    }
  }

  It '<Scenario>' -ForEach @(
    @{ Scenario = 'ordinary update'; Latest = '12.39.4'; First = '12.40.0'; Expected = '12.40.0' }
    @{ Scenario = 'no update without Force'; Latest = '12.39.4'; History = '12.39.2' }
    @{ Scenario = 'forced replay of latest with fresh metadata and no checkpoint'; Force = $true; Latest = '12.39.4'; History = '12.39.2'; Replay = '12.39.4'; Expected = '12.39.4'; NumericLog = $true }
    @{ Scenario = 'newer release returned on replay'; Force = $true; Latest = '12.39.4'; History = '12.39.2'; Replay = '12.40.0'; Expected = '12.40.0' }
    @{ Scenario = 'older release returned on replay'; Force = $true; Latest = '12.39.4'; History = '12.39.1'; Replay = '12.39.2' }
    @{ Scenario = 'no update on replay'; Force = $true; Latest = '12.39.4'; History = '12.39.2' }
    @{ Scenario = 'no previous cursor'; Force = $true; Latest = '12.39.4' }
    @{ Scenario = 'no checkpoint and no update'; Force = $true }
    @{ Scenario = 'newer release discovered before reading history'; Force = $true; Latest = '12.39.4'; First = '12.40.0'; Expected = '12.40.0' }
    @{ Scenario = 'rollback on initial forced request'; Force = $true; Latest = '12.39.4'; First = '12.39.2' }
    @{ Scenario = 'bootstrap cursor with missing notes'; Force = $true; First = '12.39.4'; Expected = '12.39.4'; MissingNotes = $true }
  ) {
    $dir = (New-Item -ItemType Directory (Join-Path $TestDrive ([guid]::NewGuid()))).FullName
    Copy-Item -LiteralPath "$source/Config.yaml", "$source/Script.ps1", "$source/Ice.ps1" -Destination $dir
    $statePath = Join-Path $dir 'State.yaml'
    if ($Latest) {
      $prior = @{
        Version   = $Latest
        Installer = @(@{ Architecture = $Architecture; InstallerUrl = 'https://downloads.example.invalid/saved.exe' })
        Locale    = @(@{ Locale = 'en-US'; Key = 'ReleaseNotes'; Value = 'Stale saved notes' })
      }
      if ($NumericLog) {
        @{ StateFormat = 2; State = $prior; SourceInputCursor = $History } | ConvertTo-Yaml -OutFile "$dir/Log_1.yaml"
      } else {
        $prior | ConvertTo-Yaml -OutFile $statePath
        if ($History) { @{ Version = $History } | ConvertTo-Yaml -OutFile "$dir/Log_20261201T072830Z.yaml" }
      }
    }
    $before = @(Get-ChildItem -LiteralPath $dir -Filter '*.yaml' | Get-FileHash | Sort-Object Path)
    $task = New-DumplingsPackageTaskContext -Properties @{ Name = $Package; Path = $dir }
    $task.Config.StateFormat | Should -Be 2
    $task.Config.Ice.Fields | Should -Be @('ReleaseTime', 'ReleaseNotes')
    $task.Config.Ice.RetryRuns | Should -Be 3
    $task.Config.Ice.Locale | Should -BeExactly 'en-US'

    $Global:DumplingsOutput = Join-Path $dir 'Outputs'
    $Global:DumplingsCache = (New-Item -ItemType Directory "$dir/cache").FullName
    $Global:DumplingsStorage = [hashtable]::Synchronized(@{
        __DumplingsWinGetSubmissionClaims = [Collections.Concurrent.ConcurrentDictionary[string, string]]::new([StringComparer]::OrdinalIgnoreCase)
      })
    $Global:DumplingsPreference = @{
      Force = [bool]$Force; EnableSubmit = $true; Dry = $true; EnableWrite = $false; EnableMessage = $false
      SkipInstallerAnalysis = $true; LocalRepoPath = "$dir/repo"; WinGetOriginRepoOwner = 'offline'
    }
    $manifest = Copy-Object $reference
    $manifest.PackageIdentifier = $Package
    $manifest.PackageVersion = '12.39.1'
    $manifest.Installers[0].Architecture = $Architecture
    $leaf = Get-WinGetLocalPackagePath -PackageIdentifier $Package -PackageVersion $manifest.PackageVersion -RootPath "$dir/repo/manifests"
    $null = New-Item -ItemType Directory $leaf -Force
    $manifest | ConvertTo-Yaml -OutFile "$leaf/$Package.yaml"
    Mock Get-WinGetGitHubApiTokenUser -ModuleName WinGetSubmission { @{ login = 'offline' } }
    Mock Get-WinGetGitHubBranch -ModuleName WinGetSubmission { throw 'Unexpected remote repository lookup' }
    Mock Find-WinGetGitHubPullRequest -ModuleName WinGetSubmission { throw 'Unexpected pull request lookup' }
    Mock Register-PackageTaskInstallerSignature -ModuleName WinGetManifestUpdate {}
    Mock Get-WebResponseHeader -ModuleName WinGetManifestUpdate { throw 'Unexpected release date lookup' }
    Mock Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate {
      $Uri.AbsoluteUri | Should -BeExactly $expectedUrl
      [IO.File]::WriteAllText($DestinationPath, $installerBytes)
      @{ DestinationPath = $DestinationPath; FinalUri = $Uri.AbsoluteUri; HttpStatusCode = 200; ResponseHeaders = '' }
    }

    $initial = $Latest ?? '10.24.26'
    $responses[$initial] = if ($First) {
      if ($MissingNotes) { Get-PostmanResponseFixture $First '{"Release Notes":" "}' } else { Get-PostmanResponseFixture $First }
    }
    if ($History) { $responses[$History] = if ($Replay) { Get-PostmanResponseFixture $Replay } }
    $expectedUrl = if ($Expected) { (Get-PostmanResponseFixture $Expected).url }
    $expectedCalls = @($initial; if ($Force -and !$First -and $History) { $History })

    try { & $task.ScriptPath -Context $task }
    finally { $task.ArtifactOwner.Dispose() }
    $calls.ToArray() | Should -Be $expectedCalls
    $after = @(Get-ChildItem -LiteralPath $dir -Filter '*.yaml' | Get-FileHash | Sort-Object Path)
    Compare-Object $before $after -Property Path, Hash | Should -BeNullOrEmpty

    if (!$Expected) {
      $task.IceSnapshot | Should -BeNullOrEmpty
      $task.SourceInputCursor | Should -BeNullOrEmpty
      $task.PendingTaskUpdate | Should -BeNullOrEmpty
      Test-Path -LiteralPath "$Global:DumplingsOutput/WinGet" | Should -BeFalse
      Should -Invoke Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate -Times 0 -Exactly
      return
    }
    $task.SourceInputCursor | Should -BeExactly $expectedCalls[-1]
    $registration = $task.IceSnapshot
    $registration.Lookup.currentVersion | Should -BeExactly $expectedCalls[-1]
    $registration.Lookup.platform | Should -BeExactly $Platform
    $registration.Lookup.channel | Should -BeExactly 'stable'
    $registration.Contains('Response') | Should -BeFalse
    $registration.RetryRuns | Should -Be 3
    if ($MissingNotes) { $registration.MissingFields | Should -Be @('ReleaseNotes') }
    else { $registration.MissingFields | Should -HaveCount 0 }
    $registration.Target.PackageIdentifier | Should -BeExactly $Package
    $registration.Target.PackageVersion | Should -BeExactly $Expected
    $registration.Target.SourceVersion | Should -BeExactly $Expected
    $registration.Target.PackageLocale | Should -BeExactly 'en-US'
    $task.PendingTaskUpdate.Completed | Should -BeTrue
    ([datetimeoffset]$task.CurrentState.ReleaseTime).UtcDateTime | Should -Be $releaseTime.UtcDateTime
    $task.Logs | Should -Contain 'Running in dry mode. Exiting...'
    Should -Invoke Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate -Times 1 -Exactly

    $path = "$Global:DumplingsOutput/WinGet/$Package/$Expected"
    $published = Read-WinGetLocalManifests -PackageIdentifier $Package -Path $path | ConvertFrom-WinGetManifestYaml
    $published.PackageVersion | Should -BeExactly $Expected
    $published.Installers | Should -HaveCount 1
    $published.Installers[0].Architecture | Should -BeExactly $Architecture
    $published.Installers[0].InstallerUrl | Should -BeExactly $expectedUrl
    $published.Installers[0].InstallerSha256 | Should -BeExactly ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($installerBytes))))
    ([datetime]$published.Installers[0].ReleaseDate).ToString('yyyy-MM-dd') | Should -BeExactly '2026-12-01'
    if ($MissingNotes) { $published.DefaultLocalization.ReleaseNotes | Should -BeNullOrEmpty }
    else { $published.DefaultLocalization.ReleaseNotes | Should -BeExactly $notes }
  }

  It 'recovers only a confirmed current full submission (<Scenario>)' -ForEach @(
    @{ Scenario = 'interrupt before PR'; ExpectedReceipt = 'Submitted'; ExpectedPosts = 1 }
    @{ Scenario = 'failed branch creation followed by a fresh integrity check'; IntegrityRetry = $true; ExpectedReceipt = 'Submitted'; ExpectedPosts = 1 }
    @{ Scenario = 'no changes after retry'; EmptyDiff = $true; ExpectedReceipt = 'NoChanges'; ExpectedPosts = 0 }
    @{ Scenario = 'already published'; Published = '12.40.0'; ExpectedReceipt = 'AlreadyPublished'; ExpectedPosts = 0 }
    @{ Scenario = 'existing identical PR'; Existing = $true; ExpectedReceipt = 'Submitted'; ExpectedPosts = 0 }
    @{ Scenario = 'lost response with visible PR'; Attempted = $true; Visible = $true; ExpectedReceipt = 'Submitted'; ExpectedPosts = 1 }
    @{ Scenario = 'lost response without visible PR'; Attempted = $true; Failure = '*could not be confirmed*'; ExpectedPosts = 1 }
    @{ Scenario = 'different PR head'; Attempted = $true; Visible = $true; DifferentHead = $true; Failure = '*could not be confirmed*'; ExpectedPosts = 1 }
    @{ Scenario = 'submission initially disabled'; InitiallyDisabled = $true; ExpectedPosts = 0 }
    @{ Scenario = 'recovery writes disabled'; NoWrite = $true; ExpectedPosts = 0 }
    @{ Scenario = 'recovery submission disabled'; NoSubmit = $true; ExpectedPosts = 0 }
    @{ Scenario = 'recovery is dry'; DryReplay = $true; ExpectedPosts = 0 }
    @{ Scenario = 'profile changed'; ProfileChanged = $true; Failure = '*does not match the current WinGet profile*'; ExpectedPosts = 0 }
    @{ Scenario = 'configured package changed'; ConfigChanged = $true; Failure = '*does not match the current WinGet profile*'; ExpectedPosts = 0 }
    @{ Scenario = 'unversioned URL'; Unversioned = $true; Failure = '*expected version-pinned installer URL*'; ExpectedPosts = 0 }
    @{ Scenario = 'upstream moved ahead'; Published = '12.41.0'; Failure = '*older than upstream*'; ExpectedPosts = 0 }
    @{ Scenario = 'source rolled back'; Rollback = $true; ExpectedPosts = 0 }
    @{ Scenario = 'foreign PR blocks recovery even under Force'; Blocking = $true; Failure = '*block submission*'; ExpectedPosts = 0 }
    @{ Scenario = 'PR discovery failed'; SearchFailed = $true; Failure = '*offline PR discovery failure*'; ExpectedPosts = 0 }
  ) {
    $dir = (New-Item -ItemType Directory (Join-Path $TestDrive ([guid]::NewGuid()))).FullName
    Copy-Item -LiteralPath "$source/Config.yaml", "$source/Script.ps1", "$source/Ice.ps1" -Destination $dir
    $old = '12.39.4'
    $latest = '12.40.0'
    @{ Version = $old; Installer = @(); Locale = @() } | ConvertTo-Yaml -OutFile "$dir/State.yaml"
    $release = Get-PostmanResponseFixture $latest
    $release.url = $Unversioned ? 'https://dl.pstmn.io/download/latest' : "https://dl.pstmn.io/download/version/$latest/$Platform"
    $responses[$old] = $release
    $responses[$latest] = if ($Rollback) { Get-PostmanResponseFixture '12.39.3' }

    if ($IntegrityRetry) {
      $publisherSha = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($installerBytes)))
      # Postman's real response has no hash. Supply one in this fixture's task copy
      # so the normal snapshot and updater can exercise a publisher declaration.
      $scriptPath = Join-Path $dir 'Script.ps1'
      $script = Get-Content -LiteralPath $scriptPath -Raw
      $anchor = 'InstallerUrl = $Response.url'
      [regex]::Matches($script, [regex]::Escape($anchor)).Count | Should -Be 1
      $script.Replace($anchor, "$anchor`r`n  InstallerSha256 = '$publisherSha'") | Set-Content -LiteralPath $scriptPath
      $configPath = Join-Path $dir 'Config.yaml'
      $config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Yaml -Ordered
      $config.WinGetInstallerAcquisitionPolicy = 'Full'
      $config | ConvertTo-Yaml -OutFile $configPath -Force
    }

    $Global:DumplingsOutput = "$dir/Outputs"
    $Global:DumplingsCache = (New-Item -ItemType Directory "$dir/cache").FullName
    $Global:DumplingsStorage = [hashtable]::Synchronized(@{
        __DumplingsWinGetSubmissionClaims = [Collections.Concurrent.ConcurrentDictionary[string, string]]::new([StringComparer]::OrdinalIgnoreCase)
      })
    $Global:DumplingsPreference = @{
      Force = $false; EnableSubmit = !$InitiallyDisabled; Dry = $false; EnableWrite = $true; EnableMessage = $false
      SkipInstallerAnalysis = $true; LocalRepoPath = "$dir/repo"; WinGetOriginRepoOwner = 'offline'
    }
    $manifest = Copy-Object $reference
    $manifest.PackageIdentifier = $Package
    $manifest.PackageVersion = $old
    $manifest.Installers[0].Architecture = $Architecture
    $leaf = Get-WinGetLocalPackagePath -PackageIdentifier $Package -PackageVersion $old -RootPath "$dir/repo/manifests"
    $null = New-Item -ItemType Directory $leaf -Force
    $manifest | ConvertTo-Yaml -OutFile "$leaf/$Package.yaml"

    $remote = @{ Initial = $true; Posts = 0; Branches = 0; ReadsByHead = 0; WrongBytes = $false; Downloads = 0; SignatureReads = 0 }
    Mock Get-WinGetGitHubApiTokenUser -ModuleName WinGetSubmission { @{ login = 'offline' } }
    Mock Get-WinGetGitHubBranch -ModuleName WinGetSubmission {
      if ($remote.Initial -and !$Attempted -and !$IntegrityRetry) { throw 'simulated stop after acceptance' }
      @{ object = @{ sha = 'a' * 40 } }
    }
    Mock Get-WinGetGitHubPackageVersion -ModuleName WinGetSubmission {
      $RepoOwner | Should -BeExactly 'microsoft'
      $RepoBranch | Should -BeExactly ('a' * 40)
      if (!$remote.Initial -and $Published) { $Published } else { $old }
    }
    Mock Find-WinGetGitHubPullRequest -ModuleName WinGetSubmission {
      if ($SearchFailed) { throw 'offline PR discovery failure' }
      if ($Blocking -or $Existing) {
        return @{ incomplete_results = $false; total_count = 1; items = @(@{
              title = "New version: $Package version $latest"; number = 8; html_url = 'https://example.invalid/pull/8'
              user = @{ login = $Existing ? 'offline' : 'someone' }
            }) 
        }
      }
      @{ incomplete_results = $false; total_count = 0; items = @() }
    }
    Mock Register-PackageTaskInstallerSignature -ModuleName WinGetManifestUpdate { $remote.SignatureReads++ }
    Mock Get-WebResponseHeader -ModuleName WinGetManifestUpdate { throw 'Unexpected release date lookup' }
    Mock Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate {
      $Uri.AbsoluteUri | Should -BeExactly $release.url
      $remote.Downloads++
      [IO.File]::WriteAllText($DestinationPath, ($remote.WrongBytes ? 'Wrong bytes for the pinned version' : $installerBytes))
      @{ DestinationPath = $DestinationPath; FinalUri = $Uri.AbsoluteUri; HttpStatusCode = 200; ResponseHeaders = '' }
    }
    Mock New-WinGetGitHubBranch -ModuleName WinGetSubmission {
      $remote.Branches++
      if ($IntegrityRetry -and $remote.Initial) { throw 'simulated branch creation failure after integrity verification' }
      @{ object = @{ sha = 'b' * 40 } }
    }
    Mock Add-WinGetGitHubManifests -ModuleName WinGetSubmission { 'c' * 40 }
    Mock Get-WinGetSubmissionCandidateChange -ModuleName WinGetSubmission {
      if (!$EmptyDiff) { [pscustomobject]@{ filename = 'fixture.yaml'; status = 'added'; sha = 'd' * 40 } }
    }
    Mock Get-WinGetGitHubPullRequestFile -ModuleName WinGetSubmission {
      $PullRequestNumber | Should -Be 8
      [pscustomobject]@{ filename = 'fixture.yaml'; status = 'added'; sha = 'd' * 40 }
    }
    Mock Invoke-WinGetSubmissionCandidateBranchCleanup -ModuleName WinGetSubmission {}
    Mock New-WinGetGitHubPullRequest -ModuleName WinGetSubmission {
      $remote.Posts++
      $remote.Head = $Head
      $journal = Get-Content "$dir/Data.yaml" -Raw | ConvertFrom-Yaml -Ordered
      $journal.FullSubmissionAttempts.Log_1.Branch | Should -BeExactly ($Head -split ':', 2)[1]
      $journal.FullSubmissionAttempts.Log_1.Commit | Should -BeExactly ('c' * 40)
      if ($Attempted) { throw 'simulated lost PR response' }
      @{ number = 9; title = $Title; html_url = 'https://example.invalid/pull/9' }
    }
    Mock Invoke-GitHubApi -ModuleName WinGetSubmission {
      $Uri | Should -BeExactly "https://api.github.com/repos/microsoft/winget-pkgs/pulls?state=all&head=$([uri]::EscapeDataString($remote.Head))&base=master"
      $remote.ReadsByHead++
      if ($Visible) { return , @(@{ number = 9 }) }
    }
    Mock Get-WinGetGitHubPullRequest -ModuleName WinGetSubmission {
      $PullRequestNumber | Should -Be 9
      @{
        number = 9; state = 'open'; base = @{ ref = 'master' }; user = @{ login = 'offline' }
        head = @{ sha = ($DifferentHead ? 'e' : 'c') * 40; ref = ($remote.Head -split ':', 2)[1]; repo = @{ full_name = 'offline/winget-pkgs' } }
      }
    }

    if ($InitiallyDisabled) { Invoke-PostmanFixturePoll $dir }
    elseif ($IntegrityRetry) { { Invoke-PostmanFixturePoll $dir } | Should -Throw '*simulated branch creation failure after integrity verification*' }
    elseif ($Attempted) { { Invoke-PostmanFixturePoll $dir } | Should -Throw '*simulated lost PR response*' }
    else { { Invoke-PostmanFixturePoll $dir } | Should -Throw '*simulated stop after acceptance*' }
    $snapshot = Get-Content "$dir/Log_1.yaml" -Raw | ConvertFrom-Yaml -Ordered
    $snapshot.State.Version | Should -BeExactly $latest
    $snapshot.State.Contains('FullSubmissionIntent') | Should -Be (!$InitiallyDisabled)
    $snapshotHash = (Get-FileHash "$dir/Log_1.yaml").Hash

    $remote.Initial = $false
    $Global:DumplingsPreference.EnableWrite = !$NoWrite
    $Global:DumplingsPreference.EnableSubmit = !$NoSubmit
    $Global:DumplingsPreference.Dry = [bool]$DryReplay
    if ($ProfileChanged) { $Global:DumplingsPreference.WinGetUpstreamRepoBranch = 'other' }
    if ($ConfigChanged) {
      $configPath = "$dir/Config.yaml"
      $changed = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Yaml -Ordered
      $changed.WinGetNewPackageIdentifier = 'Example.Other'
      $changed | ConvertTo-Yaml -OutFile $configPath -Force
    }
    if ($Blocking) { $Global:DumplingsPreference.Force = $Global:DumplingsPreference.IgnorePRCheck = $Global:DumplingsPreference.SkipPRCheck = $true }
    if ($IntegrityRetry) {
      $snapshot.State.Installer[0].InstallerSha256 | Should -BeExactly $publisherSha
      $remote.Downloads | Should -Be 1
      $remote.SignatureReads | Should -Be 1
      $remote.Branches | Should -Be 1
      $remote.Posts | Should -Be 0
      $remote.WrongBytes = $true
      $Global:DumplingsStorage['__DumplingsWinGetSubmissionClaims'].Clear()
      $Global:DumplingsOutput = "$dir/mismatch-output"

      { Invoke-PostmanFixturePoll $dir } | Should -Throw '*InstallerSha256 mismatch*'
      $remote.Downloads | Should -Be 2
      $remote.SignatureReads | Should -Be 1
      $remote.Branches | Should -Be 1
      $remote.Posts | Should -Be 0
      @(Get-ChildItem -LiteralPath $Global:DumplingsOutput -Filter '*.yaml' -File -Recurse) | Should -BeNullOrEmpty
      ((Get-Content "$dir/Data.yaml" -Raw | ConvertFrom-Yaml -Ordered).Submissions).Log_1 | Should -BeNullOrEmpty

      $remote.WrongBytes = $false
      $Global:DumplingsStorage['__DumplingsWinGetSubmissionClaims'].Clear()
      $Global:DumplingsOutput = "$dir/retry-output"
    }
    if ($Failure) { { Invoke-PostmanFixturePoll $dir } | Should -Throw $Failure }
    else { Invoke-PostmanFixturePoll $dir }
    $calls.ToArray() | Should -Be @(if ($IntegrityRetry) { $old; $latest; $latest } else { $old; $latest })
    if ($IntegrityRetry) {
      $remote.Downloads | Should -Be 3
      $remote.SignatureReads | Should -Be 2
      $remote.Branches | Should -Be 2
      $path = "$Global:DumplingsOutput/WinGet/$Package/$latest"
      $candidate = Read-WinGetLocalManifests -PackageIdentifier $Package -Path $path | ConvertFrom-WinGetManifestYaml
      $candidate.Installers[0].InstallerSha256 | Should -BeExactly $publisherSha
      Should -Invoke Add-WinGetGitHubManifests -ModuleName WinGetSubmission -Times 1 -Exactly
    }
    $remote.Posts | Should -Be $ExpectedPosts
    $remote.ReadsByHead | Should -Be ([int][bool]$Attempted)
    (Get-FileHash "$dir/Log_1.yaml").Hash | Should -BeExactly $snapshotHash
    $data = Get-Content "$dir/Data.yaml" -Raw | ConvertFrom-Yaml -Ordered
    $receipt = $data.Submissions.Log_1
    $receipt.Status | Should -Be $ExpectedReceipt
    [bool]$data.FullSubmissionAttempts.Log_1 | Should -Be ([bool]($Attempted -and !$ExpectedReceipt))

    if ($ExpectedReceipt) {
      $branches = $remote.Branches
      Invoke-PostmanFixturePoll $dir
      $remote.Posts | Should -Be $ExpectedPosts
      $remote.Branches | Should -Be $branches
      if ($IntegrityRetry) { $remote.Downloads | Should -Be 3 }
      # A receipt retires automatic recovery, not the operator's explicit force lookup.
      $Global:DumplingsPreference.Force = $true
      $Global:DumplingsPreference.EnableWrite = $Global:DumplingsPreference.EnableSubmit = $false
      Invoke-PostmanFixturePoll $dir
      @($calls.ToArray() | Select-Object -Last 2) | Should -Be @($latest, $old)
      $remote.Posts | Should -Be $ExpectedPosts
    }
  }

  It 'retry uses the saved cursor and only returns requested, matching metadata (<Scenario>)' -ForEach @(
    @{ Scenario = 'matching'; ResponseVersion = '12.39.4'; Found = $true }
    @{ Scenario = 'newer'; ResponseVersion = '12.40.0' }
    @{ Scenario = 'no update' }
  ) {
    $lookup = @{ channel = 'stable'; platform = $Platform; currentVersion = '12.39.2' }
    $responses[$lookup.currentVersion] = if ($ResponseVersion) { Get-PostmanResponseFixture $ResponseVersion }
    $fields = & "$source/Ice.ps1" -Target @{ SourceVersion = '12.39.4'; PackageLocale = 'en-US' } -Lookup $lookup -Fields ReleaseNotes
    $calls.ToArray() | Should -Be @('12.39.2')
    if ($Found) {
      $fields.Keys | Should -Be @('ReleaseNotes')
      $fields.ReleaseNotes | Should -BeExactly $notes
    } else {
      $fields.Count | Should -Be 0
    }
  }
}
