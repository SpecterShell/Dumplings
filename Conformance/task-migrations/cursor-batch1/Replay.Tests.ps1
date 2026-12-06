#Requires -Version 7.4
# SPDX-License-Identifier: MIT

Describe 'Previous-cursor replay (<Package>)' -Tag Offline -Skip:(-not $IsWindows) -ForEach @(
  @{
    Package = 'Meituan.CatPaw'; Bootstrap = '2025.9.5'; Prior = '2026.9.1'; Latest = '2026.9.2'; Next = '2026.10.1'
    Architecture = 'x64'; InstallerType = 'inno'; Scope = 'user'
    LatestAsset = 'catpaw-193dd236.exe'; NextAsset = 'catpaw-fixture.exe'; Date = '2026-09-02'; NextDate = '2026-10-01'
  }
  @{
    Package = 'GlassWire.GlassWire'; Bootstrap = '3.4.748'; Prior = '3.6.859'; Latest = '3.7.880'; Next = '3.8.1061'
    Architecture = 'x86'; InstallerType = 'nullsoft'; Scope = 'machine'; Date = '2025-08-27'; NextDate = '2026-06-01'
  }
) {
  BeforeAll {
    $root = [IO.Path]::GetFullPath("$PSScriptRoot/../../..")
    Import-Module PowerHTML, powershell-yaml -ErrorAction Stop
    Import-Module "$root/Core/Libraries/Logging.psm1" -Global
    . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package, Content.Html, Content.Format, Source.GitHubRelease
    $submission = (Get-Command Send-WinGetManifest -ErrorAction Stop).Module
    $savedLogin = & $submission { $Script:GitHubTokenUsername; $Script:GitHubTokenUsername = $null }
    $globals = 'DumplingsPreference', 'DumplingsStorage', 'DumplingsOutput', 'DumplingsCache'
    $saved = @{}
    foreach ($name in $globals) {
      $var = Get-Variable -Name $name -Scope Global -ErrorAction Ignore
      if ($var) { $saved[$name] = $var.Value }
    }
    $source = "$root/Tasks/$Package"
    $reference = (Get-Content "$root/Conformance/task-state/explicit-state.v1.json" -Raw | ConvertFrom-Json -AsHashtable).referenceManifest
    $payload = 'Synthetic full installer bytes'
    $sha256 = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($payload)))
    $fixtureLatest = $Latest
    $fixtureNext = $Next
    $notes = "Fixture notes for GlassWire $fixtureLatest."
    $nextNotes = "Fixture notes for GlassWire $fixtureNext."

    function Get-FixtureInstallerUrl ([string]$Version) {
      if ($Package -eq 'Meituan.CatPaw') {
        $asset = switch ($Version) {
          $fixtureLatest { $LatestAsset }
          $fixtureNext { $NextAsset }
          default { 'catpaw-62934bd5.exe' }
        }
        return "https://s3plus.meituan.net/catpaw-external-resources/ide/win32-x64/stable/$Version/$asset"
      }
      "https://download.glasswire.com/f/glasswire-setup-$Version-full.exe"
    }

    function Invoke-RestMethod {
      [CmdletBinding()]
      [OutputType([hashtable])]
      param ([uri]$Uri, [hashtable]$Headers, [hashtable]$Body, [string]$StatusCodeVariable)
      if ($Package -eq 'Meituan.CatPaw') {
        $Uri.AbsoluteUri | Should -BeExactly 'https://catpaw.meituan.com/api/ide/update/api/update/win32-x64-user/stable/latest'
        $Headers['ide-type'] | Should -BeExactly 'CatPaw'
        $Headers['tenant'] | Should -BeExactly '5282fa6645'
        $cursor = $Headers['ide-version']
      } else {
        $Uri.AbsoluteUri | Should -BeExactly 'https://api-eu-north-1.protect.glasswire.com/api/v1.1/agent/update/check'
        $Body.BUILD_TYPE | Should -BeExactly 'FULL'
        $Body.LICENSE_ID | Should -BeExactly '0'
        $cursor = $Body.v
      }
      $calls.Add($cursor)
      if (!$responses.ContainsKey($cursor)) { throw "Unexpected cursor: $cursor" }
      $result = $responses[$cursor]
      if ($result -eq 'transport error') { throw 'Frozen transport error' }
      if ($StatusCodeVariable) {
        Set-Variable -Scope 1 -Name $StatusCodeVariable -Value ($result ? 200 : 204)
        if ($result) {
          @{ productVersion = $result; url = Get-FixtureInstallerUrl ($BadResponse ? $Prior : $result) }
        }
      } elseif ($result) {
        @{ update = @{ status = 1; version = $BadResponse ? @('bad', 'version') : $result.Split('.') } }
      } else {
        @{ update = @{ status = 0 } }
      }
    }

    function Invoke-WebRequest ([uri]$Uri) {
      $Uri.AbsoluteUri | Should -BeExactly 'https://www.glasswire.com/changes/'
      # A newer heading that merely contains the requested version must not supply its notes.
      "<html><body><h3>Version ${fixtureLatest}0 - September 1, 2025</h3><p>Wrong notes</p><h3>Version $fixtureNext - June 1, 2026</h3><p>$nextNotes</p><h3>Version $fixtureLatest - August 27, 2025</h3><p>$notes</p><h3>Older release</h3></body></html>"
    }

    function Get-TempFile ([uri]$Uri, [string]$UserAgent) {
      $Uri.AbsoluteUri | Should -BeExactly (Get-FixtureInstallerUrl $Expected)
      $path = Join-Path $Global:DumplingsCache 'glasswire-fixture.exe'
      [IO.File]::WriteAllText($path, $payload)
      $path
    }

    function Invoke-FixtureRelease ($Directory) {
      $task = New-DumplingsPackageTaskContext -Properties @{ Path = $Directory; Name = $Package }
      try { & $task.ScriptPath -Context $task; $task }
      finally { $task.ArtifactOwner.Dispose() }
    }
  }

  AfterAll {
    & $submission { param ($Login) $Script:GitHubTokenUsername = $Login } $savedLogin
    foreach ($name in $globals) {
      if ($saved.ContainsKey($name)) { Set-Variable -Name $name -Scope Global -Value $saved[$name] }
      else { Remove-Variable -Name $name -Scope Global -ErrorAction Ignore }
    }
  }

  It '<Scenario>' -ForEach @(
    @{ Scenario = 'ordinary update'; Initial = 'Prior'; First = 'Latest'; Accept = 'Latest' }
    @{ Scenario = 'no update without Force'; Mode = 'Legacy' }
    @{ Scenario = 'force replays exact release through legacy history'; Mode = 'Legacy'; Force = $true; Replay = 'Latest'; Accept = 'Latest' }
    @{ Scenario = 'force prefers recorded input over legacy history'; Mode = 'Recorded'; Force = $true; Replay = 'Latest'; Accept = 'Latest' }
    @{ Scenario = 'newer release wins over history'; Mode = 'Legacy'; Force = $true; First = 'Next'; Accept = 'Next' }
    @{ Scenario = 'same-version 200 keeps the recorded input'; Mode = 'Recorded'; Force = $true; First = 'Latest'; Accept = 'Latest' }
    @{ Scenario = 'previous cursor yields a newer release'; Mode = 'Legacy'; Force = $true; Replay = 'Next'; Accept = 'Next' }
    @{ Scenario = 'older replay is rejected'; Mode = 'Legacy'; Force = $true; Replay = 'Prior' }
    @{ Scenario = 'older initial response is rejected even with Force'; Mode = 'Legacy'; Force = $true; First = 'Prior' }
    @{ Scenario = 'no release from previous cursor'; Mode = 'Legacy'; Force = $true }
    @{ Scenario = 'no earlier history'; Force = $true }
    @{ Scenario = 'malformed recorded input is rejected'; Mode = 'InvalidCursor'; Force = $true }
    @{ Scenario = 'missing checkpoint and history'; Initial = 'Bootstrap'; Force = $true }
    @{ Scenario = 'first discovery records its bootstrap input'; Initial = 'Bootstrap'; Force = $true; First = 'Latest'; Accept = 'Latest' }
    @{ Scenario = 'transport error must not trigger replay'; Mode = 'Legacy'; Force = $true; First = 'Error' }
    @{ Scenario = 'malformed replay cannot prepare a manifest'; Mode = 'Legacy'; Force = $true; Replay = 'Latest'; BadResponse = $true }
    @{ Scenario = 'saved cursor survives a write-only run and exact dry replay'; RoundTrip = $true; Initial = 'Prior'; First = 'Latest'; Accept = 'Latest' }
  ) {
    $dir = [IO.Directory]::CreateDirectory((Join-Path $TestDrive ([guid]::NewGuid()))).FullName
    Copy-Item -LiteralPath "$source/Config.yaml", "$source/Script.ps1" -Destination $dir
    $initialCursor = switch ($Initial) { 'Prior' { $Prior }; 'Bootstrap' { $Bootstrap }; default { $Latest } }
    if ($Initial -ne 'Bootstrap') {
      $priorState = @{
        Version   = $initialCursor
        Installer = @(@{ Architecture = $Architecture; InstallerUrl = Get-FixtureInstallerUrl $initialCursor })
        Locale    = @()
      }
      if ($Mode -in 'Recorded', 'InvalidCursor') {
        $recorded = $Mode -eq 'Recorded' ? $Bootstrap : 'not-a-version'
        @{ StateFormat = 2; State = $priorState; SourceInputCursor = $recorded } | ConvertTo-Yaml -OutFile "$dir/Log_1.yaml"
      } else {
        $priorState | ConvertTo-Yaml -OutFile "$dir/State.yaml"
      }
      if ($Mode) { @{ Version = $Prior } | ConvertTo-Yaml -OutFile "$dir/Log_20250101T000000Z.yaml" }
    }
    $Global:DumplingsOutput = "$dir/Outputs"
    $Global:DumplingsCache = [IO.Directory]::CreateDirectory("$dir/cache").FullName
    $Global:DumplingsStorage = [hashtable]::Synchronized(@{
        __DumplingsWinGetSubmissionClaims = [Collections.Concurrent.ConcurrentDictionary[string, string]]::new([StringComparer]::OrdinalIgnoreCase)
      })
    $Global:DumplingsPreference = @{
      Force = [bool]$Force; Dry = !$RoundTrip; EnableWrite = $true; EnableSubmit = !$RoundTrip; EnableMessage = $false
      SkipInstallerAnalysis = $true; WinGetOriginRepoOwner = 'offline'; LocalRepoPath = "$dir/repo"
    }
    $manifest = Copy-Object $reference
    $manifest.PackageIdentifier = $Package
    $manifest.PackageVersion = $Prior
    $manifest.InstallerType = $InstallerType
    $manifest.Scope = $Scope
    $manifest.Installers[0].Architecture = $Architecture
    $leaf = Get-WinGetLocalPackagePath -PackageIdentifier $Package -PackageVersion $Prior -RootPath "$dir/repo/manifests"
    $null = New-Item -ItemType Directory $leaf -Force
    $manifest | ConvertTo-Yaml -OutFile "$leaf/$Package.yaml"
    Mock Get-WinGetGitHubApiTokenUser -ModuleName WinGetSubmission { @{ login = 'offline' } }
    Mock Find-WinGetGitHubPullRequest -ModuleName WinGetSubmission { throw 'No GitHub search allowed' }
    Mock New-WinGetGitHubPullRequest -ModuleName WinGetSubmission { throw 'No publishing allowed' }
    Mock Register-PackageTaskInstallerSignature -ModuleName WinGetManifestUpdate {}
    Mock Register-PackageTaskCachedInstallerSignature -ModuleName TaskEffects {}
    Mock Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate {
      $Uri.AbsoluteUri | Should -BeExactly (Get-FixtureInstallerUrl $Expected)
      [IO.File]::WriteAllText($DestinationPath, $payload)
      @{ DestinationPath = $DestinationPath; FinalUri = $Uri.AbsoluteUri; HttpStatusCode = 200; ResponseHeaders = '' }
    }
    Mock Get-WebResponseHeader -ModuleName WinGetManifestUpdate {
      @{ Headers = @{ 'Last-Modified' = ([datetime]$expectedDate).ToString('R', [cultureinfo]::InvariantCulture) } }
    }

    $calls = [Collections.Generic.List[string]]::new()
    $responses = @{}
    $responses[$initialCursor] = switch ($First) { 'Latest' { $Latest }; 'Next' { $Next }; 'Prior' { $Prior }; 'Error' { 'transport error' } }
    $replayCursor = if ($Mode -eq 'Recorded') { $Bootstrap } else { $Prior }
    if ($Mode) { $responses[$replayCursor] = switch ($Replay) { 'Latest' { $Latest }; 'Next' { $Next }; 'Prior' { $Prior } } }
    $Expected = switch ($Accept) { 'Latest' { $Latest }; 'Next' { $Next } }
    $expectedDate = $Accept -eq 'Next' ? $NextDate : $Date
    $expectedCalls = @($initialCursor; if ($Force -and !$First -and $Mode -in 'Recorded', 'Legacy') { $replayCursor })
    $fixtureFiles = @(Get-ChildItem -LiteralPath $dir -Filter '*.yaml' | Get-FileHash | Sort-Object Path)
    if ($First -eq 'Error') {
      { Invoke-FixtureRelease $dir } | Should -Throw '*Frozen transport error*'
      $task = $null
    } elseif ($BadResponse) {
      $errorPattern = $Package -eq 'Meituan.CatPaw' ? '*stable x64 installer URL*' : '*valid release version*'
      { Invoke-FixtureRelease $dir } | Should -Throw $errorPattern
      $task = $null
    } else {
      $task = Invoke-FixtureRelease $dir
    }
    if ($RoundTrip) {
      $calls.ToArray() | Should -Be @($Prior)
      $log = Get-Content "$dir/Log_1.yaml" -Raw | ConvertFrom-Yaml -Ordered
      $log.SourceInputCursor | Should -BeExactly $Prior
      $log.State.Version | Should -BeExactly $Latest
      $fixtureFiles = @(Get-ChildItem -LiteralPath $dir -Filter '*.yaml' | Get-FileHash | Sort-Object Path)
      $Global:DumplingsPreference.Force = $Global:DumplingsPreference.Dry = $Global:DumplingsPreference.EnableSubmit = $true
      $responses[$Latest] = $null
      $calls.Clear()
      $task = Invoke-FixtureRelease $dir
      $expectedCalls = @($Latest, $Prior)
    }
    $calls.ToArray() | Should -Be $expectedCalls
    $after = @(Get-ChildItem -LiteralPath $dir -Filter '*.yaml' | Get-FileHash | Sort-Object Path)
    Compare-Object $fixtureFiles $after -Property Path, Hash | Should -BeNullOrEmpty
    if (!$Expected) {
      $task.PendingTaskUpdate | Should -BeNullOrEmpty
      Test-Path -LiteralPath "$dir/Outputs/WinGet" | Should -BeFalse
      return
    }
    $task.CurrentState.Version | Should -BeExactly $Expected
    $task.CurrentState.Installer[0].InstallerUrl | Should -BeExactly (Get-FixtureInstallerUrl $Expected)
    $expectedCursor = if ($First -eq 'Latest' -and $Mode -eq 'Recorded') { $Bootstrap } else { $expectedCalls[-1] }
    $task.SourceInputCursor | Should -BeExactly $expectedCursor
    $task.Logs | Should -Contain 'Running in dry mode. Exiting...'
    $output = "$dir/Outputs/WinGet/$Package/$Expected"
    $model = Read-WinGetLocalManifests -PackageIdentifier $Package -Path $output | ConvertFrom-WinGetManifestYaml
    $model.PackageIdentifier | Should -BeExactly $Package
    $model.PackageVersion | Should -BeExactly $Expected
    @($model.Installers).Count | Should -Be 1
    $model.Installers[0].Architecture | Should -BeExactly $Architecture
    $model.Installers[0].InstallerType | Should -BeExactly $InstallerType
    $model.Installers[0].Scope | Should -BeExactly $Scope
    $model.Installers[0].InstallerUrl | Should -BeExactly (Get-FixtureInstallerUrl $Expected)
    $model.Installers[0].InstallerSha256 | Should -BeExactly $sha256
    ([datetime]$model.Installers[0].ReleaseDate).ToString('yyyy-MM-dd') | Should -BeExactly $expectedDate
    if ($Package -eq 'GlassWire.GlassWire') {
      $model.DefaultLocalization.ReleaseNotes | Should -BeExactly ($Accept -eq 'Next' ? $nextNotes : $notes)
    } else { $model.DefaultLocalization.ReleaseNotes | Should -BeNullOrEmpty }
  }
}
