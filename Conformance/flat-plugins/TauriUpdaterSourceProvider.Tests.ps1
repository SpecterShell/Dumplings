#Requires -Version 7.6
# SPDX-License-Identifier: MIT

Describe 'Standalone Tauri updater source' -Tag Offline {
  BeforeAll {
    $Repo = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '../..')).FullName
    Import-Module (Join-Path $Repo 'Core/Libraries/Framework.psm1') -ErrorAction Stop
    Import-Module (Join-Path $Repo 'Modules/Dumplings.Plugins/Plugins/Source.Core/Libraries/Source/SourceProvider.psm1') -ErrorAction Stop
    Import-Module (Join-Path $Repo 'Core/Libraries/PluginRuntime.psm1') -ErrorAction Stop
    . (Join-Path $PSScriptRoot 'Support/Assert-FeedSourceReplayParity.ps1')
    if (-not ('TauriUpdaterFixtureHandler' -as [type])) {
      Add-Type -Path (Join-Path $PSScriptRoot 'Source.TauriUpdater/TauriUpdaterFixtureHandler.cs') -ErrorAction Stop
    }

    $Stage = & (Join-Path $Repo 'Utilities/Testing/New-DumplingsPluginStage.ps1') `
      -Destination (Join-Path $TestDrive 'Tauri updater stage') -Plugin 'Source.TauriUpdater'
    $Relocated = Join-Path $TestDrive 'relocated Tauri stage'
    Move-Item -LiteralPath $Stage.FullName -Destination $Relocated
    $StageOutput = @(. (Join-Path $Relocated 'Import-Plugins.ps1'))
    $Modules = Join-Path $Relocated 'Plugins'
    $PluginRoot = Join-Path $Modules 'Source.TauriUpdater'
    $RuntimePath = Join-Path $PluginRoot 'Runtime.ps1'
    $Def = & $RuntimePath
    $Def.Id = 'Source.TauriUpdater'
    $PluginRuntime = Start-DumplingsPluginRuntime -Plugin @($Def)
    $FeedUri = 'https://updates.example.invalid/latest.json?channel=stable'

    function New-TauriFixtureBinding ([string]$Body, [Net.HttpStatusCode]$Status = 'OK') {
      $handler = [TauriUpdaterFixtureHandler]::new($FeedUri, $Body)
      $handler.Status = $Status
      $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'providers:register' -Context @{ Registry = $Context.Registry; Scope = $Context.Scope; HttpClient = ([Net.Http.HttpClient]::new($handler)) }
      $Registry.Seal()
      @{
        Handler = $handler
        Binding = Resolve-DumplingsTaskSource -Registry $Registry -TaskName 'Test.Tauri' -Source $Source
      }
    }
  }

  AfterAll {
    if ($PluginRuntime) { $PluginRuntime.Dispose() }
  }

  BeforeEach {
    $Registry = [Dumplings.Core.ProviderRegistry]::new()
    $RunScope = [Dumplings.Core.ResourceScope]::new('Tauri updater conformance')
    $Context = @{ Registry = $Registry; Scope = $RunScope }
    $Source = @{ Provider = 'tauri-updater'; Options = @{ Uri = $FeedUri } }
  }

  AfterEach {
    try { $RunScope.Dispose() } finally { $Registry.Dispose() }
  }

  It 'stages only the source, declares one HTTP service, and owns the default bounded client' {
    $StageOutput | Should -BeNullOrEmpty
    (Get-ChildItem -LiteralPath $Modules -Directory).Name | Sort-Object | Should -Be @('Network.Http', 'Source.Core', 'Source.TauriUpdater')
    $PluginRuntime.Realm.GetSyncHookSteps('providers:register').Length | Should -Be 1
    $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'providers:register' -Context $Context
    $Registry.Seal()
    $binding = Resolve-DumplingsTaskSource -Registry $Registry -TaskName 'Test.Tauri' -Source $Source
    $binding.ScriptPath | Should -BeExactly (Join-Path $PluginRoot 'Libraries/Read-TauriUpdater.ps1')
    $binding.Services.Count | Should -Be 1
    $client = $binding.Services['http']
    $client | Should -BeOfType ([Net.Http.HttpClient])
    $client.MaxResponseContentBufferSize | Should -Be 1MB
    $RunScope.Dispose()
    { $client.CancelPendingRequests() } | Should -Throw '*disposed*'
  }

  It 'keeps the version, optional metadata and exact platform keys, and only labels artifact suffixes' {
    $before = @(Get-Module -All -Name PackageModule, InstallerParsers, Tauri, Provider.Tauri).Path -join '|'
    $Body = @'
{
  "version":"v2.5.4",
  "notes":"Offline fixtures",
  "pub_date":"2026-12-02T10:20:57Z",
  "platforms":{
    "windows-x86_64":{"url":"https://updates.example.invalid/full.zip","signature":"opaque"},
    "windows-aarch64":{"url":"https://updates.example.invalid/setup.EXE?token=fixture"},
    "darwin-aarch64":{"url":"https://updates.example.invalid/Example.app.tar.gz"},
    "CustomKey":{"url":"https://updates.example.invalid/get"}
  }
}
'@
    Assert-FeedSourceReplayParity $Repo Source.TauriUpdater $RuntimePath $Source {
      [TauriUpdaterFixtureHandler]::new($FeedUri, $Body)
    }
    $fixture = New-TauriFixtureBinding $Body
    $taskScope = $RunScope.CreateChild('Test.Tauri')
    try { $feed = Invoke-DumplingsTaskSource -Binding $fixture.Binding -Scope $taskScope }
    finally { $taskScope.Dispose() }
    $fixture.Handler.IsDisposed | Should -BeFalse
    $fixture.Handler.Requests | Should -Be 1
    $feed.Version | Should -BeExactly 'v2.5.4'
    $feed.Published | Should -BeExactly '2026-12-02T10:20:57Z'
    $feed.Notes | Should -BeExactly 'Offline fixtures'
    $feed.Platforms.Keys | Should -Be @('windows-x86_64', 'windows-aarch64', 'darwin-aarch64', 'CustomKey')
    $feed.Platforms['windows-x86_64'].Url | Should -BeExactly 'https://updates.example.invalid/full.zip'
    $feed.Platforms['windows-x86_64'].ArtifactKind | Should -BeExactly 'Archive'
    $feed.Platforms['windows-x86_64'].Signature | Should -BeExactly 'opaque'
    $feed.Platforms['windows-aarch64'].Url | Should -BeExactly 'https://updates.example.invalid/setup.EXE?token=fixture'
    $feed.Platforms['windows-aarch64'].ArtifactKind | Should -BeExactly 'WindowsInstallerCandidate'
    $feed.Platforms['windows-aarch64'].Signature | Should -BeNullOrEmpty
    $feed.Platforms['darwin-aarch64'].ArtifactKind | Should -BeExactly 'Archive'
    $feed.Platforms['CustomKey'].ArtifactKind | Should -BeExactly 'Other'
    $feed.Platforms['customkey'] | Should -BeNullOrEmpty
    (@(Get-Module -All -Name PackageModule, InstallerParsers, Tauri, Provider.Tauri).Path -join '|') | Should -BeExactly $before
    $RunScope.Dispose()
    $fixture.Handler.IsDisposed | Should -BeTrue
  }

  It 'rejects <Case> at source binding without HTTP' -ForEach @(
    @{ Case = 'missing options'; Options = @{}; Pattern = '*single option*' }
    @{ Case = 'unknown options'; Options = @{ Uri = 'https://ex.invalid/f.json'; Platform = 'windows' }; Pattern = '*single option*' }
    @{ Case = 'local path'; Options = @{ Uri = 'file:///f.json' }; Pattern = '*absolute HTTP(S)*' }
    @{ Case = 'credentials'; Options = @{ Uri = 'https://a:b@ex.invalid/f.json' }; Pattern = '*without credentials*' }
    @{ Case = 'dynamic query'; Options = @{ Uri = 'https://ex.invalid/f?arch=%7B%7Barch%7D%7D' }; Pattern = '*endpoint templates*' }
  ) {
    $handler = [TauriUpdaterFixtureHandler]::new($FeedUri, '')
    $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'providers:register' -Context @{ Registry = $Context.Registry; Scope = $Context.Scope; HttpClient = ([Net.Http.HttpClient]::new($handler)) }
    $Registry.Seal()
    $Source.Options = $Options
    { Resolve-DumplingsTaskSource -Registry $Registry -TaskName 'Test.Tauri' -Source $Source } | Should -Throw $Pattern
    $handler.Requests | Should -Be 0
  }

  It 'rejects <Case> without returning a release' -ForEach @(
    @{ Case = 'dynamic feed'; Body = '{"version":"1.2.3","url":"https://ex.invalid/app.exe"}'; Pattern = '*platforms map*' }
    @{ Case = 'empty platforms'; Body = '{"version":"1.2.3","platforms":{}}'; Pattern = '*map is empty*' }
    @{ Case = 'invalid version'; Body = '{"version":"latest","platforms":{"windows-x86_64":{"url":"https://ex.invalid/app.exe"}}}'; Pattern = '*SemVer*' }
    @{ Case = 'relative asset'; Body = '{"version":"1.2.3","platforms":{"windows-x86_64":{"url":"app.exe"}}}'; Pattern = '*absolute HTTP(S) asset URL*' }
  ) {
    $fixture = New-TauriFixtureBinding $Body
    { Invoke-DumplingsTaskSource -Binding $fixture.Binding -Scope $RunScope } | Should -Throw $Pattern
    $fixture.Handler.Requests | Should -Be 1
  }

  It 'surfaces HTTP non-success as a request failure' {
    $fixture = New-TauriFixtureBinding '' NotFound
    { Invoke-DumplingsTaskSource -Binding $fixture.Binding -Scope $RunScope } | Should -Throw '*404*'
    $fixture.Handler.Requests | Should -Be 1
  }
}
