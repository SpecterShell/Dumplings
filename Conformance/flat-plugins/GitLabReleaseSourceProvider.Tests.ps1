#Requires -Version 7.6
# SPDX-License-Identifier: MIT

Describe 'Standalone GitLab release source' -Tag Offline {
  BeforeAll {
    $Repo = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '../..')).FullName
    Import-Module (Join-Path $Repo 'Core/Libraries/Framework.psm1') -ErrorAction Stop
    Import-Module (Join-Path $Repo 'Modules/Dumplings.Plugins/Plugins/Source.Core/Libraries/Source/SourceProvider.psm1') -ErrorAction Stop
    Import-Module (Join-Path $Repo 'Core/Libraries/PluginRuntime.psm1') -ErrorAction Stop
    if (-not ('GitLabReleaseFixtureHandler' -as [type])) {
      Add-Type -Path (Join-Path $PSScriptRoot 'Source.GitLabRelease/GitLabReleaseFixtureHandler.cs') -ErrorAction Stop
    }

    $Stage = & (Join-Path $Repo 'Utilities/Testing/New-DumplingsPluginStage.ps1') `
      -Destination (Join-Path $TestDrive 'GitLab release stage') -Plugin 'Source.GitLabRelease'
    $StageOutput = @(. (Join-Path $Stage.FullName 'Import-Plugins.ps1'))
    $Modules = Join-Path $Stage.FullName 'Plugins'
    $PluginRoot = Join-Path $Modules 'Source.GitLabRelease'
    $Def = & (Join-Path $PluginRoot 'Runtime.ps1')
    $Def.Id = 'Source.GitLabRelease'
    $PluginRuntime = Start-DumplingsPluginRuntime -Plugin @($Def)
    $Uri = 'https://gitlab.com/api/v4/projects/4207231/releases/permalink/latest'
    $Feed = Get-Content -LiteralPath (Join-Path $Repo 'Conformance/task-migrations/graphviz-gitlab-release/latest.json') -Raw

    function New-GitLabFixtureBinding ([string]$Body, [Net.HttpStatusCode]$Status = 'OK') {
      $handler = [GitLabReleaseFixtureHandler]::new($Uri, $Body)
      $handler.Status = $Status
      $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'providers:register' -Context @{ Registry = $Context.Registry; Scope = $Context.Scope; HttpClient = ([Net.Http.HttpClient]::new($handler)) }
      $Registry.Seal()
      @{
        Handler = $handler
        Binding = Resolve-DumplingsTaskSource -Registry $Registry -TaskName 'Graphviz.Graphviz' -Source $Source
      }
    }
  }

  AfterAll {
    if ($PluginRuntime) { $PluginRuntime.Dispose() }
  }

  BeforeEach {
    $Registry = [Dumplings.Core.ProviderRegistry]::new()
    $RunScope = [Dumplings.Core.ResourceScope]::new('GitLab release conformance')
    $Context = @{ Registry = $Registry; Scope = $RunScope }
    $Source = @{ Provider = 'gitlab-release'; Options = @{ ProjectId = 4207231 } }
  }

  AfterEach {
    try { $RunScope.Dispose() } finally { $Registry.Dispose() }
  }

  It 'stages only the source, and the run scope owns the default bounded HTTP client' {
    $StageOutput | Should -BeNullOrEmpty
    (Get-ChildItem -LiteralPath $Modules -Directory).Name | Sort-Object | Should -Be @('Network.Http', 'Source.Core', 'Source.GitLabRelease')
    $PluginRuntime.Realm.GetSyncHookSteps('providers:register').Length | Should -Be 1
    $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'providers:register' -Context $Context
    $Registry.Seal()
    $binding = Resolve-DumplingsTaskSource -Registry $Registry -TaskName 'Graphviz.Graphviz' -Source $Source
    $binding.ScriptPath | Should -BeExactly (Join-Path $PluginRoot 'Libraries/Read-GitLabRelease.ps1')
    $binding.Services.Count | Should -Be 1
    $client = $binding.Services['http']
    $client | Should -BeOfType ([Net.Http.HttpClient])
    $client.MaxResponseContentBufferSize | Should -Be 1MB
    $RunScope.Dispose()
    { $client.CancelPendingRequests() } | Should -Throw '*disposed*'
  }

  It 'returns the unmodified release and does not follow or reclassify asset links' {
    $before = @(Get-Module -All -Name PackageModule, InstallerParsers).Path -join '|'
    $fixture = New-GitLabFixtureBinding $Feed
    $taskScope = $RunScope.CreateChild('Graphviz.Graphviz')
    try { $release = Invoke-DumplingsTaskSource -Binding $fixture.Binding -Scope $taskScope }
    finally { $taskScope.Dispose() }
    $fixture.Handler.IsDisposed | Should -BeFalse
    $fixture.Handler.Requests | Should -Be 1
    $release.tag_name | Should -BeExactly '16.1.2'
    $release.assets.links | Should -HaveCount 12
    $release.assets.links[0].name | Should -Match 'Debug'
    $release.assets.links[-1].url | Should -Match '/packages/generic/'
    ($release | ConvertTo-Json -Depth 10 -Compress) | Should -BeExactly (($Feed | ConvertFrom-Json) | ConvertTo-Json -Depth 10 -Compress)
    (@(Get-Module -All -Name PackageModule, InstallerParsers).Path -join '|') | Should -BeExactly $before
    $RunScope.Dispose()
    $fixture.Handler.IsDisposed | Should -BeTrue
  }

  It 'rejects <Case> at binding without making an HTTP request' -ForEach @(
    @{ Case = 'a missing ID'; Options = @{}; Pattern = '*single option*' }
    @{ Case = 'a host override'; Options = @{ ProjectId = 1; Host = 'private.example.invalid' }; Pattern = '*single option*' }
    @{ Case = 'a project path'; Options = @{ ProjectId = 'owner/project' }; Pattern = '*positive YAML integer*' }
    @{ Case = 'a quoted number'; Options = @{ ProjectId = '4207231' }; Pattern = '*positive YAML integer*' }
    @{ Case = 'zero'; Options = @{ ProjectId = 0 }; Pattern = '*positive YAML integer*' }
    @{ Case = 'a fractional number'; Options = @{ ProjectId = 2.5 }; Pattern = '*positive YAML integer*' }
  ) {
    $handler = [GitLabReleaseFixtureHandler]::new($Uri, '')
    $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'providers:register' -Context @{ Registry = $Context.Registry; Scope = $Context.Scope; HttpClient = ([Net.Http.HttpClient]::new($handler)) }
    $Registry.Seal()
    $Source.Options = $Options
    { Resolve-DumplingsTaskSource -Registry $Registry -TaskName 'Graphviz.Graphviz' -Source $Source } | Should -Throw $Pattern
    $handler.Requests | Should -Be 0
  }

  It 'rejects <Case> instead of emitting a release' -ForEach @(
    @{ Case = 'a list of releases'; Body = '[{"tag_name":"v2.0.0"}]' }
    @{ Case = 'a missing tag'; Body = '{"message":"No release here"}' }
    @{ Case = 'an empty tag'; Body = '{"tag_name":""}' }
  ) {
    $fixture = New-GitLabFixtureBinding $Body
    { Invoke-DumplingsTaskSource -Binding $fixture.Binding -Scope $RunScope } | Should -Throw '*nonempty tag_name*'
    $fixture.Handler.Requests | Should -Be 1
  }

  It 'surfaces HTTP non-success as a request failure' {
    $fixture = New-GitLabFixtureBinding '' NotFound
    { Invoke-DumplingsTaskSource -Binding $fixture.Binding -Scope $RunScope } | Should -Throw '*404*'
    $fixture.Handler.Requests | Should -Be 1
  }
}
