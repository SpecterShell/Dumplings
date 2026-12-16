#Requires -Version 7.6
# SPDX-License-Identifier: MIT

Describe 'Eigent GitHub Ice offline dry replay' -Tag Offline -Skip:(-not $IsWindows) {
  BeforeAll {
    $root = [IO.Path]::GetFullPath("$PSScriptRoot/../../..")
    Import-Module PowerHTML, powershell-yaml -ErrorAction Stop
    Import-Module "$root/Core/Libraries/Logging.psm1" -Global
    . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package, Content.Html, Content.Format, Source.GitHubRelease
    $source = "$root/Tasks/Eigent.Eigent"
    $reference = (Get-Content "$root/Conformance/task-state/explicit-state.v1.json" -Raw | ConvertFrom-Json -AsHashtable).referenceManifest
    $previousNotes = 'Notes that belong to 1.0.7 only.'
    $lateBody = 'Adds **search across Spaces**.'
    $lateNotes = 'Adds search across Spaces.'
    $newBody = 'Improves **system performance**.'
    $newNotes = 'Improves system performance.'
    $releaseTime = [datetimeoffset]'2026-11-17T13:33:58Z'
    $installerContent = 'Offline Eigent installer fixture'

    function Get-EigentReleaseFixture ($Version, $Body) {
      [pscustomobject]@{
        tag_name     = "v$Version"
        body         = $Body
        published_at = $releaseTime
        html_url     = "https://github.com/eigent-ai/eigent/releases/tag/v$Version"
        assets       = @([pscustomobject]@{
            name                 = "Eigent.Setup.$Version.exe"
            browser_download_url = "https://github.com/eigent-ai/eigent/releases/download/v$Version/Eigent.Setup.$Version.exe"
          })
      }
    }

    function New-EigentReplayContext {
      $task = New-DumplingsPackageTaskContext -Properties @{ Name = 'Eigent.Eigent'; Path = $dir }
      $contexts.Add($task)
      return $task
    }

    function Get-EigentDryManifest ($Version) {
      Read-WinGetLocalManifests -PackageIdentifier 'Eigent.Eigent' -Path "$Global:DumplingsOutput/WinGet/Eigent.Eigent/$Version" |
        ConvertFrom-WinGetManifestYaml
    }

    function Get-EigentInputHash {
      Get-ChildItem -LiteralPath $dir -File -Filter '*.yaml' | Get-FileHash | Sort-Object Path
    }

    function Register-EigentAcceptedFixture ($Task) {
      # Seed only the disposable state store. Never run submission with Dry disabled.
      $Global:DumplingsPreference.Dry = $false
      $Global:DumplingsPreference.EnableSubmit = $false
      try { Write-DumplingsTaskSnapshot -Context $Task -CurrentState $Task.CurrentState }
      finally {
        $Global:DumplingsPreference.EnableSubmit = $true
        $Global:DumplingsPreference.Dry = $true
      }
    }
  }

  BeforeEach {
    $saved = @{}
    foreach ($name in 'DumplingsPreference', 'DumplingsStorage', 'DumplingsOutput', 'DumplingsCache') {
      $variable = Get-Variable -Name $name -Scope Global -ErrorAction Ignore
      if ($variable) { $saved[$name] = $variable.Value }
    }
    $submission = (Get-Command Send-WinGetManifest).Module
    $savedLogin = & $submission { $Script:GitHubTokenUsername }
    $contexts = [Collections.Generic.List[object]]::new()
    $requests = [Collections.Generic.List[string]]::new()
    $deliveries = [Collections.Generic.List[object]]::new()
    $dir = (New-Item -ItemType Directory (Join-Path $TestDrive ([guid]::NewGuid()))).FullName
    Copy-Item -LiteralPath "$source/Config.yaml", "$source/Script.ps1", "$source/Ice.ps1" -Destination $dir

    $oldRelease = Get-EigentReleaseFixture '1.0.7' $previousNotes
    @{
      Version = '1.0.7'; Installer = @(@{ InstallerUrl = $oldRelease.assets[0].browser_download_url })
      Locale = @(@{ Locale = 'en-US'; Key = 'ReleaseNotes'; Value = $previousNotes })
    } | ConvertTo-Yaml -OutFile "$dir/State.yaml"

    $Global:DumplingsOutput = "$dir/Outputs"
    $Global:DumplingsCache = (New-Item -ItemType Directory "$dir/cache").FullName
    $Global:DumplingsStorage = [hashtable]::Synchronized(@{
        __DumplingsWinGetSubmissionClaims = [Collections.Concurrent.ConcurrentDictionary[string, string]]::new([StringComparer]::OrdinalIgnoreCase)
      })
    $Global:DumplingsPreference = @{
      Dry = $true; EnableSubmit = $true; EnableWrite = $true; EnableMessage = $false
      SkipInstallerAnalysis = $true; LocalRepoPath = "$dir/repo"; WinGetOriginRepoOwner = 'offline'
    }
    $manifest = Copy-Object $reference
    $manifest.PackageIdentifier = 'Eigent.Eigent'
    $manifest.PackageVersion = '1.0.7'
    $manifest.Installers[0].InstallerUrl = $oldRelease.assets[0].browser_download_url
    $manifest.ReleaseNotes = $previousNotes
    $manifest.ReleaseNotesUrl = $oldRelease.html_url
    $leaf = Get-WinGetLocalPackagePath -PackageIdentifier 'Eigent.Eigent' -PackageVersion '1.0.7' -RootPath "$dir/repo/manifests"
    $null = New-Item -ItemType Directory -Path $leaf -Force
    $manifest | ConvertTo-Yaml -OutFile "$leaf/Eigent.Eigent.yaml"

    $latest = Get-EigentReleaseFixture '1.0.8' $null
    $retry = Get-EigentReleaseFixture '1.0.8' $lateBody
    Mock Invoke-GitHubApi {
      $uri.AbsoluteUri | Should -BeExactly 'https://api.github.com/repos/eigent-ai/eigent/releases/latest'
      $requests.Add('latest')
      return $latest
    }
    Mock Invoke-GitHubApi -ModuleName TaskIce {
      $uri.AbsoluteUri | Should -BeExactly 'https://api.github.com/repos/eigent-ai/eigent/releases/tags/v1.0.8'
      $requests.Add('tags/v1.0.8')
      return $retry
    }
    Mock Invoke-GitHubApi -ModuleName WinGetSubmission { throw 'Unexpected GitHub submission transport' }
    Mock Invoke-GitHubApi -ModuleName WinGetGitHubRepo { throw 'Unexpected GitHub repository transport' }
    Mock Invoke-RestMethod -ModuleName Network.GitHub { throw 'Live HTTP is disabled for this replay' }
    Mock Get-WinGetGitHubApiTokenUser -ModuleName WinGetSubmission { @{ login = 'offline' } }
    Mock Register-PackageTaskInstallerSignature -ModuleName WinGetManifestUpdate {}
    Mock Get-WebResponseHeader -ModuleName WinGetManifestUpdate { throw 'Unexpected installer network request' }
    Mock Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate {
      $Uri.AbsoluteUri | Should -BeExactly $latest.assets[0].browser_download_url
      [IO.File]::WriteAllText($DestinationPath, $installerContent)
      @{ DestinationPath = $DestinationPath; FinalUri = $Uri.AbsoluteUri; HttpStatusCode = 200; ResponseHeaders = '' }
    }
    $savedLegacyProvider = Get-DumplingsTaskDeliveryProvider -Kind 'Legacy'
    $wrappedLegacyProvider = @{}
    if ($savedLegacyProvider) {
      foreach ($k in $savedLegacyProvider.Keys) { $wrappedLegacyProvider[$k] = $savedLegacyProvider[$k] }
    }
    $wrappedLegacyProvider['SubmitIceMetadata'] = {
      param ($Ctx, $Itm, $Vals)
      $outcome = WinGetSubmission\Submit-DumplingsIceMetadata -Context $Ctx -Item $Itm -Values $Vals
      $deliveries.Add(@{ Target = $Itm.Target; Values = $Vals; Outcome = $outcome })
      return $outcome
    }.GetNewClosure()
    Register-DumplingsTaskDeliveryProvider -Kind 'Legacy' -Handlers $wrappedLegacyProvider
  }

  AfterEach {
    if ($savedLegacyProvider) { Register-DumplingsTaskDeliveryProvider -Kind 'Legacy' -Handlers $savedLegacyProvider }
    foreach ($context in $contexts) { $context.ArtifactOwner.Dispose() }
    & $submission { param($login) $Script:GitHubTokenUsername = $login } $savedLogin
    foreach ($name in 'DumplingsPreference', 'DumplingsStorage', 'DumplingsOutput', 'DumplingsCache') {
      if ($saved.ContainsKey($name)) { Set-Variable -Name $name -Scope Global -Value $saved[$name] }
      else { Remove-Variable -Name $name -Scope Global -ErrorAction Ignore }
    }
  }

  It 'dry-prepares 1.0.8 <Case> without inheriting the previous notes' -ForEach @(
    @{ Case = 'before notes arrive'; BodyPresent = $false }
    @{ Case = 'after notes arrive'; BodyPresent = $true }
  ) {
    if ($BodyPresent) { $latest.body = $lateBody }
    $before = @(Get-EigentInputHash)
    $task = New-EigentReplayContext
    & $task.ScriptPath -Context $task
    $manifest = Get-EigentDryManifest '1.0.8'
    $manifest.PackageVersion | Should -BeExactly '1.0.8'
    $manifest.Installers[0].InstallerUrl | Should -BeExactly $latest.assets[0].browser_download_url
    $manifest.Installers[0].InstallerSha256 | Should -BeExactly ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($installerContent))))
    $manifest.DefaultLocalization.ReleaseNotesUrl | Should -BeExactly $latest.html_url
    $manifest.DefaultLocalization.ReleaseNotes | Should -Not -BeExactly $previousNotes
    if ($BodyPresent) {
      $manifest.DefaultLocalization.ReleaseNotes | Should -BeExactly $lateNotes
      $task.IceSnapshot.MissingFields | Should -BeNullOrEmpty
    } else {
      $manifest.DefaultLocalization.ReleaseNotes | Should -BeNullOrEmpty
      $task.IceSnapshot.MissingFields | Should -Be @('ReleaseNotes')
      $task.IceSnapshot.Lookup.Tag | Should -BeExactly 'v1.0.8'
      $task.IceSnapshot.Target.Repository.OriginOwner | Should -BeExactly 'offline'
    }
    $requests.ToArray() | Should -Be @('latest')
    $deliveries.Count | Should -Be 0
    Compare-Object $before @(Get-EigentInputHash) -Property Path, Hash | Should -BeNullOrEmpty
    Should -Invoke Invoke-GitHubApi -ModuleName WinGetSubmission -Times 0 -Exactly
    Should -Invoke Invoke-GitHubApi -ModuleName WinGetGitHubRepo -Times 0 -Exactly
  }

  It 'retries the saved release before newer discovery: <Case>' -ForEach @(
    @{ Case = 'late body for the correct tag'; RetryVersion = '1.0.8'; ExpectedDelivery = 1 }
    @{ Case = 'body returned for a wrong tag'; RetryVersion = '1.0.9'; ExpectedDelivery = 0 }
    @{ Case = 'saved tag does not match the source version'; RetryVersion = '1.0.8'; WrongLookup = $true; ExpectedDelivery = 0 }
  ) {
    $first = New-EigentReplayContext
    & $first.ScriptPath -Context $first
    if ($WrongLookup) { $first.IceSnapshot.Lookup.Tag = 'v1.0.9' }
    Register-EigentAcceptedFixture $first
    $before = @(Get-EigentInputHash)
    $requests.Clear()

    $retry = Get-EigentReleaseFixture $RetryVersion $lateBody
    $latest = Get-EigentReleaseFixture '1.0.9' $newBody
    $next = New-EigentReplayContext
    Import-Module "$root/Core/Libraries/PluginRuntime.psm1" -ErrorAction Stop
    $pkgDef = & "$root/Modules/Dumplings.Plugins/Plugins/Task.Package/Runtime.ps1"
    $pkgDef.Id = 'Task.Package'
    $pkgRuntime = Start-DumplingsPluginRuntime -Plugin $pkgDef -Confirm:$false
    try {
      Invoke-DumplingsPluginHook -Runtime $pkgRuntime -Name 'task:before' -Context @{
        Task = $next; InvocationId = 'fixture-retry'; Preference = $Global:DumplingsPreference
      }
    } finally { $pkgRuntime.Dispose() }
    & $next.ScriptPath -Context $next

    $expectedRequests = @(if (!$WrongLookup) { 'tags/v1.0.8' }; 'latest')
    $requests.ToArray() | Should -Be $expectedRequests
    $deliveries.Count | Should -Be $ExpectedDelivery
    if ($ExpectedDelivery) {
      $deliveries[0].Target.PackageVersion | Should -BeExactly '1.0.8'
      $deliveries[0].Target.SourceVersion | Should -BeExactly '1.0.8'
      $deliveries[0].Target.PackageLocale | Should -BeExactly 'en-US'
      $deliveries[0].Values.ReleaseNotes | Should -BeExactly $lateNotes
      $deliveries[0].Outcome | Should -BeExactly 'DryRun'
    }
    (Get-EigentDryManifest '1.0.8').DefaultLocalization.ReleaseNotes | Should -BeNullOrEmpty
    (Get-EigentDryManifest '1.0.9').DefaultLocalization.ReleaseNotes | Should -BeExactly $newNotes
    $next.IceSnapshot.MissingFields | Should -BeNullOrEmpty
    $next.TaskData.PendingMetadata[0].RemainingRuns | Should -Be 3
    Compare-Object $before @(Get-EigentInputHash) -Property Path, Hash | Should -BeNullOrEmpty
    Should -Invoke Invoke-GitHubApi -ModuleName WinGetSubmission -Times 0 -Exactly
    Should -Invoke Invoke-GitHubApi -ModuleName WinGetGitHubRepo -Times 0 -Exactly
  }

  It 'does not register or resubmit an unchanged complete release with <Checkpoint>' -ForEach @(
    @{ Checkpoint = 'a v2 snapshot'; Legacy = $false }
    @{ Checkpoint = 'legacy state at rollout'; Legacy = $true }
  ) {
    $latest.body = $lateBody
    if ($Legacy) {
      @{
        Version = '1.0.8'; Installer = @(@{ InstallerUrl = $latest.assets[0].browser_download_url })
        Locale = @(@{ Locale = 'en-US'; Key = 'ReleaseNotes'; Value = $lateNotes })
      } | ConvertTo-Yaml -OutFile "$dir/State.yaml" -Force
    } else {
      $first = New-EigentReplayContext
      & $first.ScriptPath -Context $first
      Register-EigentAcceptedFixture $first
    }
    $before = @(Get-EigentInputHash)
    $requests.Clear()

    $Global:DumplingsOutput = "$dir/unchanged-output"
    $next = New-EigentReplayContext
    Import-Module "$root/Core/Libraries/PluginRuntime.psm1" -ErrorAction Stop
    $pkgDef = & "$root/Modules/Dumplings.Plugins/Plugins/Task.Package/Runtime.ps1"
    $pkgDef.Id = 'Task.Package'
    $pkgRuntime = Start-DumplingsPluginRuntime -Plugin $pkgDef -Confirm:$false
    try {
      Invoke-DumplingsPluginHook -Runtime $pkgRuntime -Name 'task:before' -Context @{
        Task = $next; InvocationId = 'fixture-unchanged'; Preference = $Global:DumplingsPreference
      }
    } finally { $pkgRuntime.Dispose() }
    & $next.ScriptPath -Context $next
    $requests.ToArray() | Should -Be @('latest')
    $deliveries.Count | Should -Be 0
    $next.IceSnapshot | Should -BeNullOrEmpty
    $next.TaskData.PendingMetadata | Should -BeNullOrEmpty
    Test-Path -LiteralPath "$Global:DumplingsOutput/WinGet" | Should -BeFalse
    Compare-Object $before @(Get-EigentInputHash) -Property Path, Hash | Should -BeNullOrEmpty
  }
}
