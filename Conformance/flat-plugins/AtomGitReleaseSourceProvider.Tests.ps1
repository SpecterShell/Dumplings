#Requires -Version 7.6
# SPDX-License-Identifier: MIT

Describe 'Standalone AtomGit release source' -Tag Offline {
  BeforeAll {
    $repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
    Import-Module "$repo/Core/Libraries/Framework.psm1" -ErrorAction Stop
    Import-Module "$repo/Modules/Dumplings.Plugins/Plugins/Source.Core/Libraries/Source/SourceProvider.psm1" -ErrorAction Stop
    Import-Module "$repo/Core/Libraries/PluginRuntime.psm1" -ErrorAction Stop
    if (-not ('GitLabReleaseFixtureHandler' -as [type])) {
      Add-Type -Path "$PSScriptRoot/Source.GitLabRelease/GitLabReleaseFixtureHandler.cs" -ErrorAction Stop
    }
    $stage = & "$repo/Utilities/Testing/New-DumplingsPluginStage.ps1" `
      -Plugin Source.AtomGitRelease -Destination (Join-Path $TestDrive 'AtomGit isolated stage')
    $loaded = @(. (Join-Path $stage.FullName 'Import-Plugins.ps1'))
    $modules = Join-Path $stage.FullName 'Plugins'
    $runtimePath = Join-Path $modules 'Source.AtomGitRelease/Runtime.ps1'
    $def = & $runtimePath
    $def.Id = 'Source.AtomGitRelease'
    $pluginRuntime = Start-DumplingsPluginRuntime -Plugin @($def)
    $uri = 'https://api.atomgit.com/api/v5/repos/atomgit_atomcode/atomcode/releases/latest'
    $payload = Get-Content "$repo/Conformance/task-migrations/atomcode-atomgit-release/latest.json" -Raw

    function Register-FixtureClient ([string]$Body, [Net.HttpStatusCode]$Status = 'OK') {
      $handler = [GitLabReleaseFixtureHandler]::new($uri, $Body)
      $handler.Status = $Status
      $hookContext = @{ Registry = $context.Registry; Scope = $context.Scope; HttpClient = ([Net.Http.HttpClient]::new($handler)) }
      $null = Invoke-DumplingsPluginHook -Runtime $pluginRuntime -Name 'providers:register' -Context $hookContext
      $registry.Seal()
      $handler
    }
  }

  AfterAll {
    if ($pluginRuntime) { $pluginRuntime.Dispose() }
  }

  BeforeEach {
    $registry = [Dumplings.Core.ProviderRegistry]::new()
    $scope = [Dumplings.Core.ResourceScope]::new('AtomGit release fixture')
    $context = @{ Registry = $registry; Scope = $scope }
    $source = @{ Provider = 'atomgit-release'; Options = @{ Repository = 'atomgit_atomcode/atomcode' } }
  }

  AfterEach {
    try { $scope.Dispose() } finally { $registry.Dispose() }
  }

  It 'stages one plugin and owns the default bounded HTTP client' {
    $loaded | Should -BeNullOrEmpty
    (Get-ChildItem -LiteralPath $modules -Directory).Name | Sort-Object | Should -Be @('Network.Http', 'Source.AtomGitRelease', 'Source.Core')
    $null = Invoke-DumplingsPluginHook -Runtime $pluginRuntime -Name 'providers:register' -Context $context
    $registry.Seal()
    $binding = Resolve-DumplingsTaskSource -Registry $registry -TaskName 'AtomGit.AtomCode' -Source $source
    $binding.ScriptPath | Should -BeExactly (Join-Path $modules 'Source.AtomGitRelease/Libraries/Read-AtomGitRelease.ps1')
    $client = $binding.Services['http']
    $client.MaxResponseContentBufferSize | Should -Be 1MB
    $scope.Dispose()
    { $client.CancelPendingRequests() } | Should -Throw '*disposed*'
  }

  It 'reads the exact public endpoint once and returns the unmodified release' {
    $handler = Register-FixtureClient $payload
    $binding = Resolve-DumplingsTaskSource -Registry $registry -TaskName 'AtomGit.AtomCode' -Source $source
    $taskScope = $scope.CreateChild('AtomGit.AtomCode')
    try { $release = Invoke-DumplingsTaskSource -Binding $binding -Scope $taskScope }
    finally { $taskScope.Dispose() }
    $handler.Requests | Should -Be 1
    $handler.IsDisposed | Should -BeFalse
    $release.tag_name | Should -BeExactly 'v5.2.10'
    $release.assets.name | Should -Be @('v5.2.10.zip', 'atomcode-v5.2.10-linux-x64.tar.gz', 'atomcode-v5.2.10-windows-x64.exe')
    ($release | ConvertTo-Json -Depth 8 -Compress) | Should -BeExactly (($payload | ConvertFrom-Json) | ConvertTo-Json -Depth 8 -Compress)
    $scope.Dispose()
    $handler.IsDisposed | Should -BeTrue
  }

  It 'rejects <Case> during binding before invoking HTTP' -ForEach @(
    @{ Case = 'missing repository'; Options = @{} }
    @{ Case = 'the old split options'; Options = @{ Owner = 'example'; Repository = 'repo' } }
    @{ Case = 'a host override'; Options = @{ Repository = 'example/repo'; Host = 'example.invalid' } }
    @{ Case = 'a full URL'; Options = @{ Repository = 'https://example.invalid/a/b' } }
    @{ Case = 'an encoded path'; Options = @{ Repository = 'example%2fextra/repo' } }
    @{ Case = 'an extra segment'; Options = @{ Repository = 'example/group/repo' } }
    @{ Case = 'a dot owner'; Options = @{ Repository = './repo' } }
    @{ Case = 'a dot repository'; Options = @{ Repository = 'example/..' } }
    @{ Case = 'query injection'; Options = @{ Repository = 'example/repo?key=value' } }
  ) {
    $handler = Register-FixtureClient ''
    $source.Options = $Options
    { Resolve-DumplingsTaskSource -Registry $registry -TaskName 'AtomGit.AtomCode' -Source $source } | Should -Throw '*atomgit-release*'
    $handler.Requests | Should -Be 0
  }

  It 'rejects <Case> instead of returning an update candidate' -ForEach @(
    @{ Case = 'a release list'; Body = '[{"tag_name":"v1.2.3","assets":[]}]' }
    @{ Case = 'an empty tag'; Body = '{"tag_name":"","assets":[]}' }
    @{ Case = 'non-array assets'; Body = '{"tag_name":"v1.2.3","assets":{}}' }
  ) {
    $handler = Register-FixtureClient $Body
    $binding = Resolve-DumplingsTaskSource -Registry $registry -TaskName 'AtomGit.AtomCode' -Source $source
    { Invoke-DumplingsTaskSource -Binding $binding -Scope $scope } | Should -Throw '*AtomGit release object*'
    $handler.Requests | Should -Be 1
  }

  It 'propagates HTTP failures' {
    $handler = Register-FixtureClient '' NotFound
    $binding = Resolve-DumplingsTaskSource -Registry $registry -TaskName 'AtomGit.AtomCode' -Source $source
    { Invoke-DumplingsTaskSource -Binding $binding -Scope $scope } | Should -Throw '*404*'
    $handler.Requests | Should -Be 1
  }
}
