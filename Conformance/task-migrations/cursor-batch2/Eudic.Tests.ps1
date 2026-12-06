#Requires -Version 7.4
# SPDX-License-Identifier: MIT

Describe 'Eudic provider and consumer' -Tag Offline -Skip:(-not $IsWindows) {
  BeforeAll {
    $repo = [IO.Path]::GetFullPath("$PSScriptRoot/../../..")
    . "$PSScriptRoot/Support.ps1"
    $scope = Enter-CursorReplayScope $repo
    $package = 'EuSoft.Eudic'
    $provider = '#EuSoft.Eudic'
    $prior = '26.11.3'
    $fixtureLatest = '26.11.4'
    $next = '26.11.5'
    $payload = 'synthetic Eudic full installer bytes'
    $sha = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($payload)))
    $installer = 'https://static.frdic.com/pkg/eudic_win.exe'

    function Get-EudicFixtureRelease ([string]$Version, [string]$Date, [string]$Notes) {
      @{
        version      = $Version
        url          = "https://static.frdic.com/pkg/update_en_win32_$($Version.Replace('.', '')).exe?v=$Version"
        publish_date = $Date
        info         = "Eudic $Version`n$Notes"
      }
    }

    function Invoke-RestMethod {
      [CmdletBinding()]
      param ([uri]$Uri, [hashtable]$Headers, [string]$StatusCodeVariable)
      $Uri.AbsoluteUri | Should -BeExactly 'https://api.frdic.com/api/v2/appsupport/checkversion'
      $client = [string]$Headers.EudicUserAgent
      $client | Should -Match '^/eusoft_eudic_en_win32/[\d.]+//$'
      $cursor = $client.Split('/')[2]
      $calls.Add($cursor)
      if (!$replies.ContainsKey($cursor)) { throw "Unexpected Eudic cursor $cursor" }
      $response = $replies[$cursor]
      Set-Variable -Scope 1 -Name $StatusCodeVariable -Value ($null -eq $response ? 204 : 200)
      return $response
    }
    function Invoke-WebRequest ([uri]$Uri, [string]$Method) {
      $Uri.GetLeftPart([UriPartial]::Path) | Should -BeExactly $installer
      $Method | Should -BeExactly 'Head'
      @{ Headers = @{ 'Last-Modified' = @('Wed, 25 Nov 2026 01:00:00 GMT') } }
    }
    function Get-TempFile ([uri]$Uri) {
      $Uri.GetLeftPart([UriPartial]::Path) | Should -BeExactly $installer
      $file = Join-Path $Global:DumplingsCache 'eudic-fixture.exe'
      [IO.File]::WriteAllText($file, $payload)
      $file
    }
    function Read-ProductVersionFromExe {
      param ([Parameter(ValueFromPipeline)]$Path)
      process { (Get-FileHash -LiteralPath $Path).Hash | Should -BeExactly $sha; "$selected.0" }
    }
  }
  AfterAll { Exit-CursorReplayScope $scope }

  It '<Scenario>' -ForEach @(
    @{ Scenario = 'ordinary no-update hydrates the existing catalog' }
    @{ Scenario = 'forced replay preserves existing catalog metadata'; Force = $true; First = 'None'; Replay = 'Latest' }
    @{ Scenario = 'same release fills a missing catalog key in memory'; Force = $true; Replay = 'Latest'; Missing = $true; ExpectedNotes = 'Fresh fixture notes.' }
    @{ Scenario = 'newer release from the first request bypasses history'; Force = $true; First = 'Next'; ExpectedNotes = 'Newer fixture notes.' }
    @{ Scenario = 'newer release from previous cursor reaches its own consumer version'; Force = $true; Replay = 'Next'; ExpectedNotes = 'Newer fixture notes.' }
    @{ Scenario = 'older replay leaves the catalog unchanged'; Force = $true; Replay = 'Old' }
    @{ Scenario = 'unrelated HTTP 200 string stops the provider'; Force = $true; First = 'Text'; Reject = $true }
    @{ Scenario = 'URL and JSON version mismatch stops the provider'; Force = $true; Replay = 'Mismatch'; Reject = $true }
    @{ Scenario = 'record the actual source input in a write-only fixture'; First = 'Next'; Persist = $true; ExpectedNotes = 'Newer fixture notes.' }
  ) {
    $root = [IO.Directory]::CreateDirectory((Join-Path $TestDrive ([guid]::NewGuid()))).FullName
    $p = New-CursorReplayDirectory $root $repo $provider
    $c = New-CursorReplayDirectory $root $repo $package
    $newest = (Get-EudicFixtureRelease $fixtureLatest '2026-11-24' 'Fresh fixture notes.')
    $newer = Get-EudicFixtureRelease $next '2026-12-03' 'Newer fixture notes.'
    $previous = Get-EudicFixtureRelease $prior '2026-11-23' 'Old notes must not replace a newer catalog entry.'
    @{ Version = $fixtureLatest; Installer = @(@{ InstallerUrl = $newest.url }); Locale = @() } |
      ConvertTo-Yaml -OutFile "$p/State.yaml"
    @{ Version = $prior; Installer = @(@{ InstallerUrl = $previous.url }); Locale = @() } |
      ConvertTo-Yaml -OutFile "$p/Log_20261123T180200Z.yaml"
    @{ Version = "$prior.0"; Installer = @(@{ InstallerUrl = $installer }); Locale = @() } |
      ConvertTo-Yaml -OutFile "$c/State.yaml"
    $catalog = [ordered]@{ $prior = @{ ReleaseTime = '2026-11-23'; ReleaseNotesCN = 'Historical fixture notes.' } }
    if (!$Missing) { $catalog[$fixtureLatest] = @{ ReleaseTime = '2026-11-24'; ReleaseNotesCN = 'Saved fixture notes.' } }
    $catalog | ConvertTo-Yaml -OutFile "$p/Releases.yaml"

    $calls = [Collections.Generic.List[string]]::new()
    $replies = @{
      $fixtureLatest = switch ($First) { 'Next' { $newer }; 'Text' { 'upstream maintenance' } }
      $prior         = switch ($Replay) {
        'Latest' { $newest }
        'Next' { $newer }
        'Old' { $previous }
        'Mismatch' { $newest + @{} | ForEach-Object { $_.url = $previous.url; $_ } }
      }
    }
    $Global:DumplingsPreference = New-CursorDryPreference $c -Force:$Force
    $Global:DumplingsPreference.EnableWrite = $true
    if ($Persist) { $Global:DumplingsPreference.Dry = $Global:DumplingsPreference.EnableSubmit = $false }
    $pBefore = @(Get-CursorReplayFiles $p)
    $cBefore = @(Get-CursorReplayFiles $c)
    if ($Reject) {
      { Invoke-CursorFixtureTask $p $provider } | Should -Throw '*matching Windows release object*'
    } else {
      $providerTask = Invoke-CursorFixtureTask $p $provider
    }
    $calls.ToArray() | Should -Be @($fixtureLatest; if ($Force -and $First -notin 'Next', 'Text') { $prior })
    if ($Persist) {
      $written = Get-Content "$p/Log_1.yaml" -Raw | ConvertFrom-Yaml -Ordered
      $written.State.Version | Should -BeExactly $next
      $written.SourceInputCursor | Should -BeExactly $fixtureLatest
    } else { Compare-Object $pBefore @(Get-CursorReplayFiles $p) -Property Path, Hash | Should -BeNullOrEmpty }
    if ($Reject) { return }
    if ($Replay -eq 'Old') {
      $providerTask.PendingTaskUpdate | Should -BeNullOrEmpty
      $Global:DumplingsStorage.Eudic[$prior].ReleaseNotesCN | Should -BeExactly 'Historical fixture notes.'
    }
    $selected = ($First -eq 'Next' -or $Replay -eq 'Next') ? $next : $fixtureLatest
    $Global:DumplingsStorage.Eudic[$selected].ReleaseNotesCN | Should -BeExactly ($ExpectedNotes ?? 'Saved fixture notes.')

    Add-CursorReference $c $package "$prior.0" @(@{ InstallerType = 'nullsoft'; Scope = 'machine' }) -ChineseLocale
    $Global:DumplingsPreference.Force = $Global:DumplingsPreference.Dry = $Global:DumplingsPreference.EnableSubmit = $true
    $Global:DumplingsPreference.EnableWrite = $false
    Mock Get-WinGetGitHubApiTokenUser -ModuleName WinGetSubmission { @{ login = 'offline' } }
    Mock Register-PackageTaskCachedInstallerSignature -ModuleName TaskEffects {}
    Mock New-WinGetGitHubPullRequest -ModuleName WinGetSubmission { throw 'No publishing allowed' }
    Mock Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate { throw 'Unexpected installer download after the consumer supplied a hash' }
    $consumerTask = Invoke-CursorFixtureTask $c $package
    $consumerTask.Logs | Should -Contain 'Running in dry mode. Exiting...'
    Compare-Object $cBefore @(Get-CursorReplayFiles $c) -Property Path, Hash | Should -BeNullOrEmpty
    $manifest = Read-CursorManifest $c $package "$selected.0"
    $manifest.PackageVersion | Should -BeExactly "$selected.0"
    $manifest.Installers | Should -HaveCount 1
    $manifest.Installers[0].InstallerUrl | Should -Match "^$([regex]::Escape($installer))\?t=\d{8}$"
    $manifest.Installers[0].InstallerSha256 | Should -BeExactly $sha
    ([datetime]$manifest.Installers[0].ReleaseDate).ToString('yyyy-MM-dd') | Should -BeExactly ($selected -eq $next ? '2026-12-03' : '2026-11-24')
    $locale = Get-Content "$c/Outputs/WinGet/$package/$selected.0/$package.locale.zh-CN.yaml" -Raw | ConvertFrom-Yaml -Ordered
    $locale.ReleaseNotes | Should -BeExactly ($ExpectedNotes ?? 'Saved fixture notes.')
  }
}
