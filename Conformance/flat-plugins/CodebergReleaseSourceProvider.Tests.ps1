#Requires -Version 7.6
# SPDX-License-Identifier: MIT

Describe 'Standalone Codeberg release source' -Tag Offline {
  BeforeAll {
    $Repo = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '../..')).FullName
    Import-Module (Join-Path $Repo 'Core/Libraries/Framework.psm1') -ErrorAction Stop
    Import-Module (Join-Path $Repo 'Modules/Dumplings.Plugins/Plugins/Source.Core/Libraries/Source/SourceProvider.psm1') -ErrorAction Stop
    Import-Module (Join-Path $Repo 'Core/Libraries/PluginRuntime.psm1') -ErrorAction Stop
    if (-not ('CodebergReleaseFixtureHandler' -as [type])) {
      Add-Type -Path (Join-Path $PSScriptRoot 'Source.CodebergRelease/CodebergReleaseFixtureHandler.cs') -ErrorAction Stop
    }

    $Stage = & (Join-Path $Repo 'Utilities/Testing/New-DumplingsPluginStage.ps1') `
      -Destination (Join-Path $TestDrive 'Codeberg release stage') -Plugin 'Source.CodebergRelease'
    $StageOutput = @(. (Join-Path $Stage.FullName 'Import-Plugins.ps1'))
    $Modules = Join-Path $Stage.FullName 'Plugins'
    $PluginRoot = Join-Path $Modules 'Source.CodebergRelease'
    $Def = & (Join-Path $PluginRoot 'Runtime.ps1')
    $Def.Id = 'Source.CodebergRelease'
    $PluginRuntime = Start-DumplingsPluginRuntime -Plugin @($Def)
    $Uri = 'https://codeberg.org/api/v1/repos/librewolf/bsys6/releases/latest'
    $Feed = Get-Content -LiteralPath (Join-Path $Repo 'Conformance/task-migrations/librewolf-codeberg-release/latest.json') -Raw -ErrorAction Stop

    function New-CodebergFixtureBinding ([string]$Body, [Net.HttpStatusCode]$Status = 'OK') {
      $handler = [CodebergReleaseFixtureHandler]::new($Uri, $Body)
      $handler.Status = $Status
      $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'providers:register' -Context @{ Registry = $Context.Registry; Scope = $Context.Scope; HttpClient = ([Net.Http.HttpClient]::new($handler)) }
      $Registry.Seal()
      @{
        Handler = $handler
        Binding = Resolve-DumplingsTaskSource -Registry $Registry -TaskName 'LibreWolf.LibreWolf' -Source $Source
      }
    }
  }

  AfterAll {
    if ($PluginRuntime) { $PluginRuntime.Dispose() }
  }

  BeforeEach {
    $Registry = [Dumplings.Core.ProviderRegistry]::new()
    $RunScope = [Dumplings.Core.ResourceScope]::new('Codeberg release conformance')
    $Context = @{ Registry = $Registry; Scope = $RunScope }
    $Source = @{ Provider = 'codeberg-release'; Options = @{ Repository = 'librewolf/bsys6' } }
  }

  AfterEach {
    try { $RunScope.Dispose() } finally { $Registry.Dispose() }
  }

  It 'stages only the source, and the run scope owns the default bounded HTTP client' {
    $StageOutput | Should -BeNullOrEmpty
    (Get-ChildItem -LiteralPath $Modules -Directory).Name | Sort-Object | Should -Be @('Network.Http', 'Source.CodebergRelease', 'Source.Core')
    $PluginRuntime.Realm.GetSyncHookSteps('providers:register').Length | Should -Be 1
    $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'providers:register' -Context $Context
    $Registry.Seal()
    $binding = Resolve-DumplingsTaskSource -Registry $Registry -TaskName 'LibreWolf.LibreWolf' -Source $Source
    $binding.ScriptPath | Should -BeExactly (Join-Path $PluginRoot 'Libraries/Read-CodebergRelease.ps1')
    $binding.Services.Count | Should -Be 1
    $client = $binding.Services['http']
    $client | Should -BeOfType ([Net.Http.HttpClient])
    $client.MaxResponseContentBufferSize | Should -Be 1MB
    $RunScope.Dispose()
    { $client.CancelPendingRequests() } | Should -Throw '*disposed*'
  }

  It 'returns the unmodified release and does not follow or reclassify asset links' {
    $before = @(Get-Module -All -Name PackageModule, InstallerParsers).Path -join '|'
    $fixture = New-CodebergFixtureBinding $Feed
    $taskScope = $RunScope.CreateChild('LibreWolf.LibreWolf')
    try { $release = Invoke-DumplingsTaskSource -Binding $fixture.Binding -Scope $taskScope }
    finally { $taskScope.Dispose() }
    $fixture.Handler.IsDisposed | Should -BeFalse
    $fixture.Handler.Requests | Should -Be 1
    $release.tag_name | Should -BeExactly '161.0.1-1'
    $release.assets | Should -HaveCount 8
    $release.assets[0].name | Should -Match 'arm64-msix'
    $release.assets[2].browser_download_url | Should -BeExactly 'https://dl.librewolf.net/librewolf/161.0.1-1/librewolf-161.0.1-1-windows-arm64-setup.exe'
    ($release | ConvertTo-Json -Depth 10 -Compress) | Should -BeExactly (($Feed | ConvertFrom-Json) | ConvertTo-Json -Depth 10 -Compress)
    (@(Get-Module -All -Name PackageModule, InstallerParsers).Path -join '|') | Should -BeExactly $before
    $RunScope.Dispose()
    $fixture.Handler.IsDisposed | Should -BeTrue
  }

  It 'rejects <Case> at binding without making an HTTP request' -ForEach @(
    @{ Case = 'a missing repository'; Options = @{}; Pattern = '*single option*' }
    @{ Case = 'a host override'; Options = @{ Repository = 'librewolf/bsys6'; Host = 'private.example.invalid' }; Pattern = '*single option*' }
    @{ Case = 'a URL'; Options = @{ Repository = 'https://codeberg.org/librewolf/bsys6' }; Pattern = '*owner/repository*' }
    @{ Case = 'an extra path segment'; Options = @{ Repository = 'librewolf/bsys6/releases' }; Pattern = '*owner/repository*' }
    @{ Case = 'a dot segment'; Options = @{ Repository = 'librewolf/..' }; Pattern = '*owner/repository*' }
    @{ Case = 'an encoded separator'; Options = @{ Repository = 'librewolf/bsys6%2Freleases' }; Pattern = '*owner/repository*' }
  ) {
    $handler = [CodebergReleaseFixtureHandler]::new($Uri, '')
    $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'providers:register' -Context @{ Registry = $Context.Registry; Scope = $Context.Scope; HttpClient = ([Net.Http.HttpClient]::new($handler)) }
    $Registry.Seal()
    $Source.Options = $Options
    { Resolve-DumplingsTaskSource -Registry $Registry -TaskName 'LibreWolf.LibreWolf' -Source $Source } | Should -Throw $Pattern
    $handler.Requests | Should -Be 0
  }

  It 'rejects <Case> instead of emitting a release' -ForEach @(
    @{ Case = 'a list of releases'; Body = '[{"tag_name":"v2.0.0"}]' }
    @{ Case = 'a missing tag'; Body = '{"message":"No release here"}' }
    @{ Case = 'an empty tag'; Body = '{"tag_name":""}' }
  ) {
    $fixture = New-CodebergFixtureBinding $Body
    { Invoke-DumplingsTaskSource -Binding $fixture.Binding -Scope $RunScope } | Should -Throw '*nonempty tag_name*'
    $fixture.Handler.Requests | Should -Be 1
  }

  It 'surfaces HTTP non-success as a request failure' {
    $fixture = New-CodebergFixtureBinding '' NotFound
    { Invoke-DumplingsTaskSource -Binding $fixture.Binding -Scope $RunScope } | Should -Throw '*404*'
    $fixture.Handler.Requests | Should -Be 1
  }
}
