#Requires -Version 7.6
# SPDX-License-Identifier: MIT

BeforeDiscovery {
  $packages = Get-Content "$PSScriptRoot/Packages.json" -Raw | ConvertFrom-Json -AsHashtable
  $cases = @(
    foreach ($fixture in $packages) {
      @{ Package = $fixture.Package; Fixture = $fixture; Scenario = 'Exact' }
    }
    foreach ($scenario in 'WrongProduct', 'WrongLocale', 'DifferentVersion', 'DuplicateVersion', 'UnrelatedSibling', 'EmptyNotes', 'NonOK', 'Retry') {
      @{ Package = $packages[0].Package; Fixture = $packages[0]; Scenario = $scenario }
    }
  )
}

Describe 'Redisant bilingual Ice offline manifests' -Tag Offline -Skip:(-not $IsWindows) {
  BeforeAll {
    $repo = [IO.Path]::GetFullPath("$PSScriptRoot/../../..")
    . "$PSScriptRoot/../cursor-batch2/Support.ps1"
    $scope = Enter-CursorReplayScope $repo
    $oldVersion = '0.0.1'
    $published = [datetime]::new(2026, 7, 17, 23, 59, 0, [DateTimeKind]::Utc)

    function New-RedisantArchive ($Path, $Nested) {
      $stream = [IO.File]::Create($Path)
      $zip = [IO.Compression.ZipArchive]::new($stream, [IO.Compression.ZipArchiveMode]::Create)
      try {
        foreach ($name in 'readme.txt', $Nested.Replace('\', '/'), 'later.exe') {
          $entry = $zip.CreateEntry($name, [IO.Compression.CompressionLevel]::NoCompression)
          $entry.LastWriteTime = [datetimeoffset]'2026-07-17T23:59:00Z'
          $writer = [IO.StreamWriter]::new($entry.Open())
          try { $writer.Write("Synthetic archive entry: $name") }
          finally { $writer.Dispose() }
        }
      } finally { $zip.Dispose() }
    }

    function New-RedisantHistory ($Version, $ProductPath, [bool]$Chinese, $Notes, $Scenario) {
      $path = "$($ProductPath.TrimEnd('/'))/download"
      $logo = $Scenario -ceq 'WrongProduct' ? '/differentproduct' : $ProductPath
      $label = ($Chinese -and $Scenario -cne 'WrongLocale') ? '&#x4e0b;&#x8f7d;' : 'Download'
      $row = '<div class="download-li"><span class="version">{0}</span></div>'
      $exact = $row -f $Version
      $notesList = if ($Scenario -ceq 'EmptyNotes') { "<ul class='update-ul'><li>&nbsp;</li></ul>" }
      else { "<ul class='update-ul'><li>$Notes</li></ul>" }
      if ($Scenario -ceq 'LegacyExact') {
        return "<html><main><article>$exact$notesList</article></main></html>"
      }
      $body = @(
        $row -f "$Version.1"
        '<ul class="update-ul"><li>Later release.</li></ul>'
        if ($Scenario -cne 'DifferentVersion') {
          $exact
          if ($Scenario -ceq 'UnrelatedSibling') { '<aside>Not part of the release.</aside>' }
          '<!-- The real site places commented out date markup here. -->'
          $notesList
          '<ul class="update-ul"><li>Unrelated second notes list.</li></ul>'
          if ($Scenario -ceq 'DuplicateVersion') { $exact; $notesList }
        }
        $row -f '0.0.1'
        '<ul class="update-ul"><li>Previous release.</li></ul>'
      ) -join [Environment]::NewLine
      "<html lang='zh-CN'><header><a id='logo' href='$logo'></a><nav><a href='$path'>$label</a></nav></header><main><article>$body</article></main></html>"
    }
  }
  AfterAll { Exit-CursorReplayScope $scope }

  It '<Package> / <Scenario>' -ForEach $cases {
    $root = [IO.Directory]::CreateDirectory((Join-Path $TestDrive ([guid]::NewGuid()))).FullName
    $dir = New-CursorReplayDirectory $root $repo $Package
    if (!$Fixture.StateOnly) {
      Copy-Item -LiteralPath "$repo/Tasks/$Package/Ice.ps1" -Destination $dir
      Copy-Item -LiteralPath "$repo/Tasks/Redisant.Changelog" -Destination $root -Recurse
    }
    @{ Version = $oldVersion; Installer = @(); Locale = @() } | ConvertTo-Yaml -OutFile "$dir/State.yaml"
    $Global:DumplingsPreference = New-CursorDryPreference $dir -Force
    $Global:DumplingsPreference.EnableWrite = $true
    Add-CursorReference $dir $Package $oldVersion @(@{
        InstallerType = 'zip'; NestedInstallerType = 'portable'
        NestedInstallerFiles = @(@{ RelativeFilePath = 'old.exe' })
      }) -ChineseLocale

    $archive = "$Global:DumplingsCache/frozen.zip"
    New-RedisantArchive $archive $Fixture.Nested
    $sha = (Get-FileHash -LiteralPath $archive).Hash
    $version = $Fixture.Version
    $english = "Frozen $Package $version notes."
    $chinese = "$Package $version &#x53d1;&#x884c;&#x8bf4;&#x660e;"
    $page = "$($Fixture.ProductPath.TrimEnd('/'))/download"
    $englishUri = "https://www.redisant.com$page"
    $chineseUri = "https://www.redisant.cn$page"
    $historyScenario = $Fixture.StateOnly ? 'LegacyExact' : 'Exact'
    $responses = @{
      $englishUri = @{ StatusCode = 200; Content = New-RedisantHistory $version $Fixture.ProductPath $false $english $historyScenario }
      $chineseUri = @{
        StatusCode = $Scenario -ceq 'NonOK' ? 302 : 200
        Content    = New-RedisantHistory $version $Fixture.ProductPath $true $chinese ($Scenario -ceq 'Exact' ? $historyScenario : ($Scenario -ceq 'Retry' ? 'DifferentVersion' : $Scenario))
      }
    }
    Mock Invoke-GitHubApi {
      if ([string]$Uri -cne $Fixture.Api) { throw "Unexpected GitHub discovery URL: $Uri" }
      $assets = @(
        @{ name = "decoy-$version.dmg"; browser_download_url = 'https://example.invalid/decoy.dmg' }
        if ($Package -cne 'Redisant.DataAssistant') {
          @{ name = "decoy-$version-linux.zip"; browser_download_url = 'https://example.invalid/decoy-linux.zip' }
        }
        @{ name = ($Fixture.Asset -split '/')[-1]; browser_download_url = $Fixture.Asset }
        @{ name = "decoy-$version-windows.zip"; browser_download_url = 'https://example.invalid/decoy-windows.zip' }
      )
      @{ tag_name = $Fixture.VersionSource -ceq 'asset' ? 'v0.9.0' : "v$version"; published_at = $published; assets = $assets }
    }
    $installerRequests = [Collections.Generic.List[string]]::new()
    function Get-TempFile ([uri]$Uri) {
      if ([string]$Uri -cne $Fixture.Asset) { throw "Unexpected installer asset: $Uri" }
      $installerRequests.Add($Uri.AbsoluteUri)
      $archive
    }
    Mock Invoke-WebRequest -ModuleName TaskIce {
      if ($MaximumRedirection -ne 0 -or !$responses.ContainsKey($Uri.AbsoluteUri)) {
        throw "Unexpected Ice request: $Uri"
      }
      $responses[$Uri.AbsoluteUri]
    }
    Mock Invoke-WebRequest {
      if (!$Fixture.StateOnly -or !$responses.ContainsKey($Uri.AbsoluteUri)) {
        throw "Unexpected inline changelog request: $Uri"
      }
      $responses[$Uri.AbsoluteUri].Content
    }
    Mock Get-WinGetGitHubApiTokenUser -ModuleName WinGetSubmission { @{ login = 'offline' } }
    Mock Invoke-GitHubApi -ModuleName WinGetSubmission { throw 'Unexpected remote GitHub request' }
    Mock New-WinGetGitHubPullRequest -ModuleName WinGetSubmission { throw 'No publishing allowed' }
    Mock Register-PackageTaskCachedInstallerSignature -ModuleName TaskEffects {}
    Mock Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate { throw 'Expected the supplied ZIP to be reused.' }

    $before = @(Get-CursorReplayFiles $dir)
    $task = Invoke-CursorFixtureTask $dir $Package
    Compare-Object $before @(Get-CursorReplayFiles $dir) -Property Path, Hash | Should -BeNullOrEmpty
    Should -Invoke Invoke-GitHubApi -Times 1 -Exactly
    $installerRequests | Should -HaveCount 1
    $task.Logs | Should -Contain 'Running in dry mode. Exiting...'
    $task.PendingTaskUpdate.Outcome | Should -BeExactly 'Forced'
    if ($Fixture.StateOnly) {
      Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Uri.AbsoluteUri -ceq $englishUri }
      Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Uri.AbsoluteUri -ceq $chineseUri }
      $task.Config.Ice | Should -BeNullOrEmpty
      $task.IceSnapshot | Should -BeNullOrEmpty
    } else {
      Should -Invoke Invoke-WebRequest -ModuleName TaskIce -Times 1 -Exactly -ParameterFilter { $Uri.AbsoluteUri -ceq $englishUri }
      Should -Invoke Invoke-WebRequest -ModuleName TaskIce -Times 1 -Exactly -ParameterFilter { $Uri.AbsoluteUri -ceq $chineseUri }
      $task.IceSnapshot | Should -HaveCount 2
      $task.IceSnapshot.Target.PackageLocale | Should -Be @('en-US', 'zh-CN')
      foreach ($registration in $task.IceSnapshot) {
        $registration.Target.PackageIdentifier | Should -BeExactly $Package
        $registration.Target.PackageVersion | Should -BeExactly $version
        $registration.Target.SourceVersion | Should -BeExactly $version
        $registration.RetryRuns | Should -Be 3
        $registration.Fields | Should -Be @('ReleaseNotes')
        if ($registration.Target.PackageLocale -ceq 'zh-CN' -and $Scenario -cne 'Exact') {
          $registration.MissingFields | Should -Be @('ReleaseNotes')
        } else {
          $registration.MissingFields | Should -BeNullOrEmpty
        }
      }
    }
    $manifest = Read-CursorManifest $dir $Package $version
    $manifest.PackageVersion | Should -BeExactly $version
    $manifest.Installers | Should -HaveCount 1
    $manifest.Installers[0].InstallerUrl | Should -BeExactly $Fixture.Asset
    $manifest.Installers[0].InstallerSha256 | Should -BeExactly $sha
    $manifest.Installers[0].NestedInstallerFiles[0].RelativeFilePath | Should -BeExactly $Fixture.Nested
    ([datetime]$manifest.Installers[0].ReleaseDate).ToString('yyyy-MM-dd') | Should -BeExactly '2026-07-17'
    $manifest.DefaultLocalization.ReleaseNotes | Should -BeExactly "- $english"
    $cnManifest = Get-Content "$Global:DumplingsOutput/WinGet/$Package/$version/$Package.locale.zh-CN.yaml" -Raw | ConvertFrom-Yaml -Ordered
    $expectedChinese = "- $([Net.WebUtility]::HtmlDecode($chinese))"
    if ($Scenario -ceq 'Exact') {
      $cnManifest.ReleaseNotes | Should -BeExactly $expectedChinese
    } else {
      $cnManifest.ReleaseNotes | Should -BeNullOrEmpty
    }
    if ($Fixture.StateOnly) {
      # A real write still upgrades the legacy snapshot without scheduling Ice.
      $Global:DumplingsPreference.Dry = $Global:DumplingsPreference.EnableSubmit = $Global:DumplingsPreference.Force = $false
      New-RedisantArchive $archive $Fixture.Nested
      $null = Invoke-CursorFixtureTask $dir $Package
      $snapshot = Get-Content "$dir/Log_1.yaml" -Raw | ConvertFrom-Yaml -Ordered
      $snapshot.StateFormat | Should -Be 2
      $snapshot.State.Version | Should -BeExactly $version
      $snapshot.IceSnapshot | Should -BeNullOrEmpty
      return
    }
    if ($Scenario -cne 'Retry') { return }

    # Accept the same release in a write-only sandbox, then dry-run a fresh invocation.
    $Global:DumplingsPreference.Dry = $Global:DumplingsPreference.EnableSubmit = $Global:DumplingsPreference.Force = $false
    New-RedisantArchive $archive $Fixture.Nested
    $null = Invoke-CursorFixtureTask $dir $Package
    $before = @(Get-CursorReplayFiles $dir)
    $responses[$chineseUri].Content = New-RedisantHistory $version $Fixture.ProductPath $true $chinese Exact
    $Global:DumplingsPreference.Dry = $Global:DumplingsPreference.EnableSubmit = $true
    Mock Submit-DumplingsIceMetadata -ModuleName WinGetSubmission {
      if (!$Global:DumplingsPreference.Dry) { throw 'Unexpected live Ice delivery' }
      'DryRun'
    }
    $retry = New-DumplingsPackageTaskContext -Properties @{ Path = $dir; Name = $Package }
    try {
      $data = Get-DumplingsTaskData -Context $retry
      $data.PendingMetadata | Should -HaveCount 1
      $data.PendingMetadata[0].Target.PackageLocale | Should -BeExactly 'zh-CN'
      $data.PendingMetadata[0].PendingFields | Should -Be @('ReleaseNotes')
      Invoke-DumplingsTaskIce -Context $retry -RunId 'redisant-dry-retry'
      & $retry.ScriptPath -Context $retry
      $retry.PendingTaskUpdate.Outcome | Should -BeExactly 'Unchanged'
    } finally { $retry.ArtifactOwner.Dispose() }
    Should -Invoke Submit-DumplingsIceMetadata -ModuleName WinGetSubmission -Times 1 -Exactly -ParameterFilter {
      $Item.Target.PackageIdentifier -ceq $Package -and $Item.Target.PackageVersion -ceq $version -and
      $Item.Target.SourceVersion -ceq $version -and $Item.Target.PackageLocale -ceq 'zh-CN' -and
      $Values.Count -eq 1 -and $Values.ReleaseNotes -ceq $expectedChinese
    }
    Should -Invoke Invoke-WebRequest -ModuleName TaskIce -Times 2 -Exactly -ParameterFilter { $Uri.AbsoluteUri -ceq $englishUri }
    Should -Invoke Invoke-WebRequest -ModuleName TaskIce -Times 3 -Exactly -ParameterFilter { $Uri.AbsoluteUri -ceq $chineseUri }
    $installerRequests | Should -HaveCount 2
    Compare-Object $before @(Get-CursorReplayFiles $dir) -Property Path, Hash | Should -BeNullOrEmpty
  }
}
