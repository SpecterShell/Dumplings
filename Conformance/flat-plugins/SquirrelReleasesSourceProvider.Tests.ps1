#Requires -Version 7.6
# SPDX-License-Identifier: MIT

Describe 'Standalone Squirrel RELEASES source' -Tag Offline {
  BeforeAll {
    $Repo = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '../..')).FullName
    Import-Module (Join-Path $Repo 'Core/Libraries/Framework.psm1') -ErrorAction Stop
    Import-Module (Join-Path $Repo 'Modules/Dumplings.Plugins/Plugins/Source.Core/Libraries/Source/SourceProvider.psm1') -ErrorAction Stop
    Import-Module (Join-Path $Repo 'Core/Libraries/PluginRuntime.psm1') -ErrorAction Stop
    . (Join-Path $PSScriptRoot 'Support/Assert-FeedSourceReplayParity.ps1')
    if (-not ('SquirrelReleasesFixtureHandler' -as [type])) {
      Add-Type -Path (Join-Path $PSScriptRoot 'Source.SquirrelReleases/SquirrelReleasesFixtureHandler.cs') -ErrorAction Stop
    }

    $Stage = & (Join-Path $Repo 'Utilities/Testing/New-DumplingsPluginStage.ps1') `
      -Destination (Join-Path $TestDrive 'Squirrel source stage') -Plugin 'Source.SquirrelReleases'
    $Relocated = Join-Path $TestDrive 'relocated Squirrel stage'
    Move-Item -LiteralPath $Stage.FullName -Destination $Relocated
    $StageOutput = @(. (Join-Path $Relocated 'Import-Plugins.ps1'))
    $Modules = Join-Path $Relocated 'Plugins'
    $PluginRoot = Join-Path $Modules 'Source.SquirrelReleases'
    $RuntimePath = Join-Path $PluginRoot 'Runtime.ps1'
    $Def = & $RuntimePath
    $Def.Id = 'Source.SquirrelReleases'
    $PluginRuntime = Start-DumplingsPluginRuntime -Plugin @($Def)
    $Uri = 'https://updates.example.invalid/RELEASES?channel=stable'
    $FixtureText = @'
# A complete release followed by a newer delta and an older complete release.
0123456789abcdef0123456789abcdef01234567 https://updates.example.invalid/win/App-1.2.3-full.nupkg?token=fixture 12345 # 50%
89abcdef0123456789abcdef0123456789abcdef App-1.2.4-delta.nupkg 2345
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA App-1.2.1-full.nupkg 3456
'@

    function New-SquirrelFixtureBinding ([string]$Body, [Net.HttpStatusCode]$Status = 'OK', [switch]$Utf16WithBom) {
      $handler = [SquirrelReleasesFixtureHandler]::new($Uri, $Body)
      $handler.Status = $Status
      $handler.Utf16WithBom = $Utf16WithBom.IsPresent
      $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'providers:register' -Context @{ Registry = $Context.Registry; Scope = $Context.Scope; HttpClient = ([Net.Http.HttpClient]::new($handler)) }
      $Registry.Seal()
      @{
        Handler = $handler
        Binding = Resolve-DumplingsTaskSource -Registry $Registry -TaskName 'Amazon.Chime' -Source $Source
      }
    }
  }

  AfterAll {
    if ($PluginRuntime) { $PluginRuntime.Dispose() }
  }

  BeforeEach {
    $Registry = [Dumplings.Core.ProviderRegistry]::new()
    $RunScope = [Dumplings.Core.ResourceScope]::new('Squirrel source conformance')
    $Context = @{ Registry = $Registry; Scope = $RunScope }
    $Source = @{ Provider = 'squirrel-releases'; Options = @{ Uri = $Uri } }
  }

  AfterEach {
    try { $RunScope.Dispose() } finally { $Registry.Dispose() }
  }

  It 'stages only the source and owns the default bounded HTTP client' {
    $StageOutput | Should -BeNullOrEmpty
    (Get-ChildItem -LiteralPath $Modules -Directory).Name | Sort-Object | Should -Be @('Network.Http', 'Source.Core', 'Source.SquirrelReleases')
    $PluginRuntime.Realm.GetSyncHookSteps('providers:register').Length | Should -Be 1
    $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'providers:register' -Context $Context
    $Registry.Seal()
    $binding = Resolve-DumplingsTaskSource -Registry $Registry -TaskName 'Amazon.Chime' -Source $Source
    $binding.ScriptPath | Should -BeExactly (Join-Path $PluginRoot 'Libraries/Read-SquirrelReleases.ps1')
    $binding.Services.Count | Should -Be 1
    $client = $binding.Services['http']
    $client | Should -BeOfType ([Net.Http.HttpClient])
    $client.MaxResponseContentBufferSize | Should -Be 1MB
    $RunScope.Dispose()
    { $client.CancelPendingRequests() } | Should -Throw '*disposed*'
  }

  It 'accepts a BOM, preserves order and integrity metadata, and leaves selection to the task' {
    $before = @(Get-Module -All -Name PackageModule, InstallerParsers, Squirrel).Path -join '|'
    $fixture = New-SquirrelFixtureBinding $FixtureText -Utf16WithBom
    $taskScope = $RunScope.CreateChild('Amazon.Chime')
    try { $entries = @(Invoke-DumplingsTaskSource -Binding $fixture.Binding -Scope $taskScope) }
    finally { $taskScope.Dispose() }
    $fixture.Handler.IsDisposed | Should -BeFalse
    $fixture.Handler.Requests | Should -Be 1
    $entries.Version | Should -Be @('1.2.3', '1.2.4', '1.2.1')
    $entries.IsDelta | Should -Be @($false, $true, $false)
    $entries[0].Sha1 | Should -BeExactly '0123456789abcdef0123456789abcdef01234567'
    $entries[0].Filename | Should -BeExactly 'App-1.2.3-full.nupkg'
    $entries[0].Filesize | Should -Be 12345
    $entries[0].BaseUrl | Should -BeExactly 'https://updates.example.invalid/win/'
    $entries[0].Query | Should -BeExactly '?token=fixture'
    $entries[0].StagingPercentage | Should -Be 0.5
    $entries[1].BaseUrl | Should -BeNullOrEmpty
    $entries[1].StagingPercentage | Should -BeNullOrEmpty
    (@(Get-Module -All -Name PackageModule, InstallerParsers, Squirrel).Path -join '|') | Should -BeExactly $before
    $RunScope.Dispose()
    $fixture.Handler.IsDisposed | Should -BeTrue
  }

  It 'returns the same complete release list through the checkout and relocated readers' {
    Assert-FeedSourceReplayParity $Repo Source.SquirrelReleases $RuntimePath $Source {
      [SquirrelReleasesFixtureHandler]::new($Uri, $FixtureText)
    }
  }

  It 'matches the checkout legacy export across mixed line endings and comments' {
    $library = Join-Path $Repo 'Modules/Dumplings.Plugins/Plugins/Installer.Squirrel/Libraries/Installers/Squirrel.psm1'
    Import-Module -Name $library -Scope Local -ErrorAction Stop
    $text = $FixtureText.ReplaceLineEndings("`n").Replace(" 12345 # 50%`n", " 12345 # 50%`r`n")
    $expected = @($text | Squirrel\ConvertFrom-SquirrelReleases)
    $fixture = New-SquirrelFixtureBinding $text
    $actual = @(Invoke-DumplingsTaskSource -Binding $fixture.Binding -Scope $RunScope)
    ($actual | ConvertTo-Json -Depth 5 -Compress) | Should -BeExactly ($expected | ConvertTo-Json -Depth 5 -Compress)
  }

  It 'rejects <Case> at binding without making an HTTP request' -ForEach @(
    @{ Case = 'a missing URI'; Options = @{}; Pattern = '*single option*' }
    @{ Case = 'unknown configuration'; Options = @{ Uri = 'https://ex.invalid/RELEASES'; Channel = 'stable' }; Pattern = '*single option*' }
    @{ Case = 'a local file'; Options = @{ Uri = 'file:///RELEASES' }; Pattern = '*absolute HTTP(S)*' }
    @{ Case = 'credentials'; Options = @{ Uri = 'https://a:b@ex.invalid/RELEASES' }; Pattern = '*without credentials*' }
  ) {
    $handler = [SquirrelReleasesFixtureHandler]::new($Uri, '')
    $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'providers:register' -Context @{ Registry = $Context.Registry; Scope = $Context.Scope; HttpClient = ([Net.Http.HttpClient]::new($handler)) }
    $Registry.Seal()
    $Source.Options = $Options
    { Resolve-DumplingsTaskSource -Registry $Registry -TaskName 'Amazon.Chime' -Source $Source } | Should -Throw $Pattern
    $handler.Requests | Should -Be 0
  }

  It 'preserves a malformed release line as an error' {
    $fixture = New-SquirrelFixtureBinding 'not a release line'
    { Invoke-DumplingsTaskSource -Binding $fixture.Binding -Scope $RunScope } | Should -Throw '*Invalid release entry*'
  }

  It 'surfaces HTTP failure before interpreting its body as releases' {
    $fixture = New-SquirrelFixtureBinding '' NotFound
    { Invoke-DumplingsTaskSource -Binding $fixture.Binding -Scope $RunScope } | Should -Throw '*404*'
    $fixture.Handler.Requests | Should -Be 1
  }
}
