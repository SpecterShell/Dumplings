#Requires -Version 7.6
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

    function Invoke-PostmanFixturePoll ($Directory, $Publication) {
      $pub = $Publication ?? (& "$PSScriptRoot/../New-OfflineLocalPublication.ps1" -RepoPath "$Directory/repo")
      $context = New-DumplingsPackageTaskContext -Properties @{ Name = $Package; Path = $Directory; Services = @{ publish = @($pub) } }
      try { & $context.ScriptPath -Context $context }
      finally { $context.ArtifactOwner.Dispose() }
    }
  }

  BeforeEach {
    $calls = [Collections.Generic.List[string]]::new()
    $responses = @{}
  }

  AfterAll {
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
      } elseif ($History) {
        @{ StateFormat = 2; State = @{ Version = $History; Installer = @(); Locale = @() } } | ConvertTo-Yaml -OutFile "$dir/Log_1.yaml"
        @{ StateFormat = 2; State = $prior } | ConvertTo-Yaml -OutFile "$dir/Log_2.yaml"
      } else {
        @{ StateFormat = 2; State = $prior } | ConvertTo-Yaml -OutFile "$dir/Log_1.yaml"
      }
    }
    $before = @(Get-ChildItem -LiteralPath $dir -Filter '*.yaml' | Get-FileHash | Sort-Object Path)
    $pub = & "$PSScriptRoot/../New-OfflineLocalPublication.ps1" -RepoPath "$dir/repo"
    $task = New-DumplingsPackageTaskContext -Properties @{ Name = $Package; Path = $dir; Services = @{ publish = @($pub) } }
    $task.Config.Ice.Fields | Should -Be @('ReleaseTime', 'ReleaseNotes')
    $task.Config.Ice.RetryRuns | Should -Be 3
    $task.Config.Ice.Locale | Should -BeExactly 'en-US'

    $Global:DumplingsOutput = Join-Path $dir 'Outputs'
    $Global:DumplingsCache = (New-Item -ItemType Directory "$dir/cache").FullName
    $Global:DumplingsStorage = [hashtable]::Synchronized(@{})
    $Global:DumplingsPreference = @{
      Force = [bool]$Force; EnableSubmit = $true; Dry = $true; EnableWrite = $false; EnableMessage = $false
      SkipInstallerAnalysis = $true
    }
    $manifest = Copy-Object $reference
    $manifest.PackageIdentifier = $Package
    $manifest.PackageVersion = '12.39.1'
    $manifest.Installers[0].Architecture = $Architecture
    $leaf = Get-WinGetLocalPackagePath -PackageIdentifier $Package -PackageVersion $manifest.PackageVersion -RootPath "$dir/repo/manifests"
    $null = New-Item -ItemType Directory $leaf -Force
    $manifest | ConvertTo-Yaml -OutFile "$leaf/$Package.yaml"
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
    $task.Logs | Should -Contain "Publication 'offline-pub': Planned"
    Should -Invoke Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate -Times 1 -Exactly

    $path = "$Global:DumplingsOutput/WinGet/$Package/offline-pub"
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

  It 'recovers an interrupted full publication on 204 next poll and honors gates (<Scenario>)' -ForEach @(
    @{ Scenario = 'interrupt before publication settles'; ExpectedReceipt = 'Committed'; ExpectedCommits = 1 }
    @{ Scenario = 'submission initially disabled'; InitiallyDisabled = $true; ExpectedCommits = 0 }
    @{ Scenario = 'recovery writes disabled'; NoWrite = $true; ExpectedCommits = 0 }
    @{ Scenario = 'recovery submission disabled'; NoSubmit = $true; ExpectedCommits = 0 }
    @{ Scenario = 'recovery is dry'; DryReplay = $true; ExpectedCommits = 0 }
    @{ Scenario = 'unversioned URL'; Unversioned = $true; Failure = '*expected version-pinned installer URL*'; ExpectedCommits = 0 }
    @{ Scenario = 'source rolled back'; Rollback = $true; ExpectedCommits = 0 }
  ) {
    $dir = (New-Item -ItemType Directory (Join-Path $TestDrive ([guid]::NewGuid()))).FullName
    Copy-Item -LiteralPath "$source/Config.yaml", "$source/Script.ps1", "$source/Ice.ps1" -Destination $dir
    $old = '12.39.4'
    $latest = '12.40.0'
    @{ StateFormat = 2; State = @{ Version = $old; Installer = @(); Locale = @() } } | ConvertTo-Yaml -OutFile "$dir/Log_1.yaml"
    $release = Get-PostmanResponseFixture $latest
    $release.url = $Unversioned ? 'https://dl.pstmn.io/download/latest' : "https://dl.pstmn.io/download/version/$latest/$Platform"
    $responses[$old] = $release
    $responses[$latest] = if ($Rollback) { Get-PostmanResponseFixture '12.39.3' }

    $Global:DumplingsOutput = "$dir/Outputs"
    $Global:DumplingsCache = (New-Item -ItemType Directory "$dir/cache").FullName
    $Global:DumplingsStorage = [hashtable]::Synchronized(@{})
    $Global:DumplingsPreference = @{
      Force = $false; EnableSubmit = !$InitiallyDisabled; Dry = $false; EnableWrite = $true; EnableMessage = $false
      SkipInstallerAnalysis = $true
    }
    $manifest = Copy-Object $reference
    $manifest.PackageIdentifier = $Package
    $manifest.PackageVersion = $old
    $manifest.Installers[0].Architecture = $Architecture
    $leaf = Get-WinGetLocalPackagePath -PackageIdentifier $Package -PackageVersion $old -RootPath "$dir/repo/manifests"
    $null = New-Item -ItemType Directory $leaf -Force
    $manifest | ConvertTo-Yaml -OutFile "$leaf/$Package.yaml"

    $pub = & "$PSScriptRoot/../New-OfflineLocalPublication.ps1" -RepoPath "$dir/repo"
    $remote = @{ Initial = $true; Commits = 0 }
    $pub.Writer | Add-Member -MemberType ScriptMethod -Name IsPlanApplied -Value { param($Ref, $Changes) $false } -Force
    $pub.Writer | Add-Member -MemberType ScriptMethod -Name Commit -Value {
      param($Ref, $Sha, $Changes)
      if ($remote.Initial) { throw 'simulated stop after acceptance' }
      $remote.Commits++
      return ('c' * 40)
    }.GetNewClosure() -Force
    Mock Register-PackageTaskInstallerSignature -ModuleName WinGetManifestUpdate {}
    Mock Get-WebResponseHeader -ModuleName WinGetManifestUpdate { throw 'Unexpected release date lookup' }
    Mock Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate {
      $Uri.AbsoluteUri | Should -BeExactly $release.url
      [IO.File]::WriteAllText($DestinationPath, $installerBytes)
      @{ DestinationPath = $DestinationPath; FinalUri = $Uri.AbsoluteUri; HttpStatusCode = 200; ResponseHeaders = '' }
    }

    if ($InitiallyDisabled) { Invoke-PostmanFixturePoll $dir $pub }
    else { { Invoke-PostmanFixturePoll $dir $pub } | Should -Throw '*simulated stop after acceptance*' }
    $snapshot = Get-Content "$dir/Log_2.yaml" -Raw | ConvertFrom-Yaml -Ordered
    $snapshot.State.Version | Should -BeExactly $latest
    $snapshot.State.Contains('FullSubmissionIntent') | Should -Be (!$InitiallyDisabled)
    $snapshotHash = (Get-FileHash "$dir/Log_2.yaml").Hash

    $remote.Initial = $false
    $Global:DumplingsPreference.EnableWrite = !$NoWrite
    $Global:DumplingsPreference.EnableSubmit = !$NoSubmit
    $Global:DumplingsPreference.Dry = [bool]$DryReplay
    if ($Failure) { { Invoke-PostmanFixturePoll $dir $pub } | Should -Throw $Failure }
    else { Invoke-PostmanFixturePoll $dir $pub }
    $calls.ToArray() | Should -Be @($old, $latest)
    $remote.Commits | Should -Be $ExpectedCommits
    (Get-FileHash "$dir/Log_2.yaml").Hash | Should -BeExactly $snapshotHash
    if ($ExpectedReceipt) {
      $data = Get-Content "$dir/Data.yaml" -Raw | ConvertFrom-Yaml -Ordered
      $receipt = @($data.Publications.Values)[0]
      $receipt.Status | Should -BeExactly $ExpectedReceipt
      Invoke-PostmanFixturePoll $dir $pub
      $remote.Commits | Should -Be $ExpectedCommits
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
