#Requires -Version 7.4
# SPDX-License-Identifier: MIT

Describe 'Build cursor replay (<Package>)' -Tag Offline -Skip:(-not $IsWindows) -ForEach @(
  @{
    Package = '8x8.Work'; Field = 'FullVersion'; Prior = '8.38.4.1'; Latest = '8.38.5.1'; ManifestVersion = '8.38.5'
    Previous = 'v8.38.4-1-ga2a5f9b755'; Current = 'v8.38.5-1-g1e8aece4ec'; Different = 'v8.38.5-1-gdeadbeef00'
    Hostname = 'cloud8.8x8.com'; Date = '2026-11-09'
  }
  @{
    Package = 'OOMOL.OOMOLStudio'; Field = 'VersionHash'; Prior = '1.5.11'; Latest = '1.6.0'; ManifestVersion = '1.6.0'
    Previous = '187809467ed951bc2f0bc99112969e3818f12480'; Current = '17dd3e440bef67a2542cb0944a84a18a37045b3f'; Different = '1111111111111111111111111111111111111111'
    Hostname = 'update.oomol.com'; Date = '2026-05-25'
  }
) {
  BeforeAll {
    $repo = [IO.Path]::GetFullPath("$PSScriptRoot/../../..")
    . "$PSScriptRoot/Support.ps1"
    $scope = Enter-CursorReplayScope $repo
    $fixturePrior = $Prior
    $fixtureLatest = $Latest
    $sha = '49C5C37BAEC0D9BDF670A851F69DA45E654234C629E7EA56519287A8B2865611'
    $payload = @{ '.exe' = 'synthetic 8x8 EXE'; '.msi' = 'synthetic 8x8 MSI' }
    $fixtureSha = @{}
    foreach ($extension in $payload.Keys) {
      $fixtureSha[$extension] = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($payload[$extension])))
    }
    $oomol = 'https://static.oomol.com/release/stable/win32/x64/OOMOL Studio-1.6.0-2026-05-25.20.exe'
    $exe = 'https://work-desktop-assets.8x8.com/prod-publish/ga/work-64-exe-v8.38.5-1.exe'
    $msi = 'https://work-desktop-assets.8x8.com/prod-publish/ga/work-64-msi-v8.38.5-1.msi'

    function Invoke-RestMethod {
      [CmdletBinding()]
      [OutputType([hashtable])]
      param ([uri]$Uri, [string]$StatusCodeVariable)
      if ($Uri.AbsoluteUri -ceq 'https://oomol.com/updates/rss.xml') {
        return @(
          @{ title = @{ '#cdata-section' = 'Release 1.6.01' }; link = 'https://oomol.com/updates/wrong' }
          @{ title = @{ '#cdata-section' = 'Release 1.6.0' }; link = 'https://oomol.com/updates/1.6.0' }
        )
      }
      $Uri.Host | Should -BeExactly $Hostname
      $requestCursor = if ($Package -eq '8x8.Work') {
        $Uri.AbsolutePath | Should -BeExactly '/vos-update/public/api/v2/asset'
        $Uri.Query | Should -Match '^\?application=work&channel=GA&platform=win32_x64&version='
        ($Uri.Query -split 'version=', 2)[1]
      } else {
        $Uri.AbsolutePath | Should -Match '^/api/update/win32-x64-user/stable/'
        $Uri.Segments[-1]
      }
      $calls.Add($requestCursor)
      if (!$replies.ContainsKey($requestCursor)) { throw "Unexpected build cursor '$requestCursor'" }
      $result = $replies[$requestCursor]
      Set-Variable -Name $StatusCodeVariable -Scope 1 -Value ($result ? 200 : 204)
      if (!$result) { return }
      if ($Package -eq '8x8.Work') { return @{ version = $result; pub_date = '11/9/26, 6:19 AM' } }
      @{ version = $result; productVersion = $result -ceq $Previous ? $fixturePrior : $fixtureLatest; sha256hash = $BadDigest ? 'b' * 64 : $sha
        url = $oomol.Replace(' ', '%20'); timestamp = 1779714332312 
      }
    }
    function Invoke-WebRequest ([uri]$Uri) {
      $Uri.AbsoluteUri | Should -BeExactly 'https://docs.8x8.com/8x8WebHelp/8x8-work-for-desktop/Content/workd/what-is-new.htm'
      '<html><body><div id="mc-main-content"><h1>Work 8.38</h1><p>Frozen release notes.</p></div></body></html>'
    }
  }
  AfterAll { Exit-CursorReplayScope $scope }

  It '<Scenario>' -ForEach @(
    @{ Scenario = 'normal upgrade uses the exact input build'; Ordinary = $true; Accept = $true }
    @{ Scenario = 'legacy previous cursor is read from the opaque field'; History = 'Legacy'; Force = $true; Accept = $true }
    @{ Scenario = 'numbered snapshot uses its recorded input'; History = 'Recorded'; Force = $true; Accept = $true }
    @{ Scenario = 'no update without force'; History = 'Legacy' }
    @{ Scenario = 'missing opaque history never falls back to display version'; History = 'MissingField'; Force = $true }
    @{ Scenario = 'previous cursor returns an older release'; History = 'Legacy'; Force = $true; Older = $true }
    @{ Scenario = 'same display version with different build is refused'; History = 'Legacy'; Force = $true; OtherBuild = $true }
    @{ Scenario = 'same build keeps the accepted digest'; History = 'Legacy'; Force = $true; BadDigest = $true }
  ) {
    $dir = New-CursorReplayDirectory $TestDrive $repo $Package
    $calls = [Collections.Generic.List[string]]::new()
    $state = [ordered]@{ Version = $Ordinary ? $Prior : $Latest; Installer = @(@{ InstallerSha256 = $sha }); Locale = @() }
    $state[$Field] = $Ordinary ? $Previous : $Current
    $recordedCursor = $Package -eq '8x8.Work' ? 'v0.0.0-0-0' : '507dabb43c68dc48d32ba20158801b2f94aa7c2b'
    if ($History -eq 'Recorded') {
      @{ StateFormat = 2; State = $state; SourceInputCursor = $recordedCursor } | ConvertTo-Yaml -OutFile "$dir/Log_1.yaml"
    } else { $state | ConvertTo-Yaml -OutFile "$dir/State.yaml" }
    if ($History) {
      $legacy = @{ Version = $Prior }
      if ($History -ne 'MissingField') { $legacy[$Field] = $Previous }
      $legacy | ConvertTo-Yaml -OutFile "$dir/Log_20260501T000000Z.yaml"
    }
    $referenceVersion = $Package -eq '8x8.Work' ? '8.38.4' : $Prior
    $variants = if ($Package -eq '8x8.Work') {
      @{ InstallerType = 'exe'; Scope = 'user'; InstallerSwitches = @{ Silent = '/S'; SilentWithProgress = '/S' } }
      @{ InstallerType = 'wix'; Scope = 'machine' }
    } else { @{ InstallerType = 'inno'; Scope = 'user' } }
    Add-CursorReference $dir $Package $referenceVersion $variants
    Mock Get-WinGetGitHubApiTokenUser -ModuleName WinGetSubmission { @{ login = 'offline' } }
    Mock Find-WinGetGitHubPullRequest -ModuleName WinGetSubmission { throw 'No GitHub queries expected in dry mode' }
    Mock New-WinGetGitHubPullRequest -ModuleName WinGetSubmission { throw 'No remote writes' }
    Mock Register-PackageTaskInstallerSignature -ModuleName WinGetManifestUpdate {}
    Mock Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate {
      if ($Package -ne '8x8.Work' -or $Uri.AbsoluteUri -cnotin $exe, $msi) { throw "Unexpected download $Uri" }
      [IO.File]::WriteAllText($DestinationPath, $payload[[IO.Path]::GetExtension($Uri.AbsolutePath)])
      @{ DestinationPath = $DestinationPath; FinalUri = $Uri.AbsoluteUri; HttpStatusCode = 200; ResponseHeaders = '' }
    }
    $Global:DumplingsPreference = New-CursorDryPreference $dir -Force:$Force
    $inputCursor = $History -eq 'Recorded' ? $recordedCursor : $Previous
    $replay = if ($Older) { $Previous } elseif ($OtherBuild) { $Different } else { $Current }
    $replies = @{ $Current = $null; $inputCursor = $replay }
    $before = @(Get-CursorReplayFiles $dir)
    $task = Invoke-CursorFixtureTask $dir $Package
    $expectedCalls = if ($Ordinary) { @($Previous) } elseif ($Force -and $History -ne 'MissingField') { @($Current, $inputCursor) } else { @($Current) }
    $calls.ToArray() | Should -Be $expectedCalls
    Compare-Object $before @(Get-CursorReplayFiles $dir) -Property Path, Hash | Should -BeNullOrEmpty
    $shouldSubmit = $Accept -or ($BadDigest -and $Package -eq '8x8.Work')
    if (!$shouldSubmit) {
      $task.PendingTaskUpdate | Should -BeNullOrEmpty
      Test-Path -LiteralPath "$dir/Outputs/WinGet" | Should -BeFalse
      return
    }
    $task.CurrentState.Version | Should -BeExactly $Latest
    $task.CurrentState[$Field] | Should -BeExactly $Current
    $task.SourceInputCursor | Should -BeExactly $inputCursor
    $task.Logs | Should -Contain 'Running in dry mode. Exiting...'
    $model = Read-CursorManifest $dir $Package $ManifestVersion
    $model.PackageVersion | Should -BeExactly $ManifestVersion
    foreach ($entry in $model.Installers) {
      ([datetime]$entry.ReleaseDate).ToString('yyyy-MM-dd') | Should -BeExactly $Date
      $entry.Architecture | Should -BeExactly 'x64'
    }
    if ($Package -eq '8x8.Work') {
      $model.Installers | Should -HaveCount 2
      ($model.Installers | Where-Object InstallerType -eq 'exe').InstallerUrl | Should -BeExactly $exe
      ($model.Installers | Where-Object InstallerType -eq 'wix').InstallerUrl | Should -BeExactly $msi
      foreach ($entry in $model.Installers) {
        $entry.InstallerSha256 | Should -BeExactly $fixtureSha[[IO.Path]::GetExtension($entry.InstallerUrl)]
      }
      $model.DefaultLocalization.ReleaseNotes | Should -BeExactly 'Frozen release notes.'
    } else {
      $model.Installers | Should -HaveCount 1
      $model.Installers[0].InstallerUrl | Should -BeExactly ($oomol.Replace(' ', '%20'))
      $model.Installers[0].InstallerSha256 | Should -BeExactly $sha
      $model.DefaultLocalization.ReleaseNotesUrl | Should -BeExactly 'https://oomol.com/updates/1.6.0'
    }
  }
}
