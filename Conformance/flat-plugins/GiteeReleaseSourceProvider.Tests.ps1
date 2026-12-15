#Requires -Version 7.6
# SPDX-License-Identifier: MIT

Describe 'Standalone Gitee release source' -Tag Offline {
  BeforeAll {
    $Repo = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '../..')).FullName
    Import-Module (Join-Path $Repo 'Core/Libraries/Framework.psm1') -Force -ErrorAction Stop
    Import-Module (Join-Path $Repo 'Modules/Dumplings.Plugins/Plugins/Source.Core/Libraries/Source/SourceProvider.psm1') -Force -ErrorAction Stop
    Import-Module (Join-Path $Repo 'Core/Libraries/PluginRuntime.psm1') -ErrorAction Stop
    if (-not ('GiteeReleaseFixtureHandler' -as [type])) {
      Add-Type -Path (Join-Path $PSScriptRoot 'Source.GiteeRelease/GiteeReleaseFixtureHandler.cs') -ErrorAction Stop
    }

    $Stage = & (Join-Path $Repo 'Utilities/Testing/New-DumplingsPluginStage.ps1') `
      -Destination (Join-Path $TestDrive 'Gitee release stage') -Plugin 'Source.GiteeRelease'
    $StageOutput = @(. (Join-Path $Stage.FullName 'Import-Plugins.ps1'))
    $Modules = Join-Path $Stage.FullName 'Plugins'
    $PluginRoot = Join-Path $Modules 'Source.GiteeRelease'
    $Def = & (Join-Path $PluginRoot 'Runtime.ps1')
    $Def.Id = 'Source.GiteeRelease'
    $PluginRuntime = Start-DumplingsPluginRuntime -Plugin @($Def)
    $Uri = 'https://gitee.com/api/v5/repos/devcpp/cterm/releases/latest'
    $Feed = Get-Content -LiteralPath (Join-Path $Repo 'Conformance/task-migrations/cterm-gitee-release/latest.json') -Raw -ErrorAction Stop

    function New-GiteeFixtureBinding ([string]$Body, [Net.HttpStatusCode]$Status = 'OK', [string]$CredentialProviderId) {
      $handler = [GiteeReleaseFixtureHandler]::new($Uri, $Body)
      $handler.Status = $Status
      $hookContext = @{ Registry = $Context.Registry; Scope = $Context.Scope; HttpClient = ([Net.Http.HttpClient]::new($handler)) }
      if ($CredentialProviderId) { $hookContext.CredentialProviderId = $CredentialProviderId }
      $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'providers:register' -Context $hookContext
      $Registry.Seal()
      @{
        Handler = $handler
        Binding = Resolve-DumplingsTaskSource -Registry $Registry -TaskName 'CTerm.CTerm' -Source $Source
      }
    }
  }

  AfterAll {
    if ($PluginRuntime) { $PluginRuntime.Dispose() }
  }

  BeforeEach {
    $previous = Get-Variable -Scope Global -Name DumplingsSecret -ErrorAction Ignore
    $hadSecrets = $null -ne $previous
    $previousSecrets = $previous.Value
    $Global:DumplingsSecret = @{ GiteeToken = 'offline-gitee-test-token' }
    $Registry = [Dumplings.Core.ProviderRegistry]::new()
    $RunScope = [Dumplings.Core.ResourceScope]::new('Gitee release conformance')
    $Context = @{ Registry = $Registry; Scope = $RunScope }
    $Source = @{ Provider = 'gitee-release'; Options = @{ Repository = 'devcpp/cterm' } }
  }

  AfterEach {
    try { $RunScope.Dispose() } finally {
      $Registry.Dispose()
      if ($hadSecrets) { $Global:DumplingsSecret = $previousSecrets }
      else { Remove-Variable -Scope Global -Name DumplingsSecret -ErrorAction Ignore }
    }
  }

  It 'stages only the source and credential dependencies, and owns the default services' {
    $StageOutput | Should -BeNullOrEmpty
    @((Get-ChildItem -LiteralPath $Modules -Directory).Name | Sort-Object) | Should -Be @('Credentials.Token', 'Network.Http', 'Source.Core', 'Source.GiteeRelease')
    $PluginRuntime.Realm.GetSyncHookSteps('providers:register').Length | Should -Be 1
    $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'providers:register' -Context $Context
    $Registry.Seal()
    $binding = Resolve-DumplingsTaskSource -Registry $Registry -TaskName 'CTerm.CTerm' -Source $Source
    $binding.ScriptPath | Should -BeExactly (Join-Path $PluginRoot 'Libraries/Read-GiteeRelease.ps1')
    $binding.Services.Count | Should -Be 2
    $client = $binding.Services['http']
    $client | Should -BeOfType ([Net.Http.HttpClient])
    $client.MaxResponseContentBufferSize | Should -Be 1MB
    $client.DefaultRequestHeaders.Authorization | Should -BeNullOrEmpty
    $credential = $binding.Services['credential.token']
    $RunScope.Dispose()
    { $client.CancelPendingRequests() } | Should -Throw '*disposed*'
    { $credential.GetToken() } | Should -Throw '*disposed*'
  }

  It 'returns the unmodified release and does not follow or reclassify asset links' {
    $before = @(Get-Module -All -Name PackageModule, InstallerParsers).Path -join '|'
    $fixture = New-GiteeFixtureBinding $Feed
    $taskScope = $RunScope.CreateChild('CTerm.CTerm')
    try { $release = Invoke-DumplingsTaskSource -Binding $fixture.Binding -Scope $taskScope }
    finally { $taskScope.Dispose() }
    $fixture.Handler.IsDisposed | Should -BeFalse
    $fixture.Handler.Requests | Should -Be 1
    $fixture.Binding.Services['http'].DefaultRequestHeaders.Authorization | Should -BeNullOrEmpty
    $release.tag_name | Should -BeExactly 'v4.1.3'
    $release.assets | Should -HaveCount 4
    $release.assets[0].name | Should -BeExactly 'CTerm-4.1.3.zip'
    $release.assets[1].browser_download_url | Should -BeExactly 'https://gitee.com/devcpp/cterm/releases/download/v4.1.3/CTerm-4.1.3.exe'
    ($release | ConvertTo-Json -Depth 10 -Compress) | Should -BeExactly (($Feed | ConvertFrom-Json) | ConvertTo-Json -Depth 10 -Compress)
    (@(Get-Module -All -Name PackageModule, InstallerParsers).Path -join '|') | Should -BeExactly $before
    $RunScope.Dispose()
    $fixture.Handler.IsDisposed | Should -BeTrue
  }

  It 'rejects <Case> at binding without making an HTTP request' -ForEach @(
    @{ Case = 'a missing repository'; Options = @{}; Pattern = '*single option*' }
    @{ Case = 'a token in task options'; Options = @{ Repository = 'devcpp/cterm'; Token = 'must-not-be-bound' }; Pattern = '*single option*' }
    @{ Case = 'a host override'; Options = @{ Repository = 'devcpp/cterm'; Host = 'private.example.invalid' }; Pattern = '*single option*' }
    @{ Case = 'a URL'; Options = @{ Repository = 'https://gitee.com/devcpp/cterm' }; Pattern = '*owner/repository*' }
    @{ Case = 'an extra path segment'; Options = @{ Repository = 'devcpp/cterm/releases' }; Pattern = '*owner/repository*' }
    @{ Case = 'a dot segment'; Options = @{ Repository = 'devcpp/..' }; Pattern = '*owner/repository*' }
    @{ Case = 'an encoded separator'; Options = @{ Repository = 'devcpp/cterm%2Freleases' }; Pattern = '*owner/repository*' }
  ) {
    $handler = [GiteeReleaseFixtureHandler]::new($Uri, '')
    $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'providers:register' -Context @{ Registry = $Context.Registry; Scope = $Context.Scope; HttpClient = ([Net.Http.HttpClient]::new($handler)) }
    $Registry.Seal()
    $Source.Options = $Options
    { Resolve-DumplingsTaskSource -Registry $Registry -TaskName 'CTerm.CTerm' -Source $Source } | Should -Throw $Pattern
    $handler.Requests | Should -Be 0
  }

  It 'rejects <Case> instead of emitting a release' -ForEach @(
    @{ Case = 'a list of releases'; Body = '[{"tag_name":"v2.0.0"}]' }
    @{ Case = 'a missing tag'; Body = '{"message":"No release here"}' }
    @{ Case = 'an empty tag'; Body = '{"tag_name":""}' }
  ) {
    $fixture = New-GiteeFixtureBinding $Body
    { Invoke-DumplingsTaskSource -Binding $fixture.Binding -Scope $RunScope } | Should -Throw '*nonempty tag_name*'
    $fixture.Handler.Requests | Should -Be 1
  }

  It 'rejects <Case> before making any request' -ForEach @(
    @{ Case = 'a missing runner token'; Token = $null }
    @{ Case = 'a malformed runner token'; Token = 'invalid diagnostic-canary' }
  ) {
    $Global:DumplingsSecret.GiteeToken = $Token
    $fixture = New-GiteeFixtureBinding $Feed
    # A valid worker global cannot replace the credential selected at startup.
    $Global:DumplingsSecret.GiteeToken = 'offline-gitee-test-token'
    $failure = { Invoke-DumplingsTaskSource -Binding $fixture.Binding -Scope $RunScope } | Should -Throw '*requires a valid GiteeToken*' -PassThru
    ($failure | Out-String) | Should -Not -Match 'diagnostic-canary|offline-gitee-test-token'
    $fixture.Handler.Requests | Should -Be 0
  }

  It 'uses an explicitly selected Credentials.Token provider in another runspace despite a conflicting global' {
    $envName = 'DUMPLINGS_TEST_GITEE_' + [guid]::NewGuid().ToString('N')
    $definition = New-DumplingsTokenCredentialDefinition -Id 'fixture.gitee'
    $definition.Config = @{ Backend = 'Environment'; EnvironmentVariable = $envName }
    [Environment]::SetEnvironmentVariable($envName, 'offline-gitee-test-token')
    try { $runtime = Start-DumplingsPluginRuntime -Plugin $definition }
    finally { [Environment]::SetEnvironmentVariable($envName, $null) }
    $worker = [powershell]::Create()
    try {
      $credential = $runtime.Registry.Resolve('credential.token', $definition.Id)
      $Registry.Register('credential.token', $definition.Id, $credential)
      $Global:DumplingsSecret.GiteeToken = 'offline-conflicting-global'
      $fixture = New-GiteeFixtureBinding -Body $Feed -CredentialProviderId $definition.Id
      $fixture.Binding.Services['credential.token'] | Should -Be $credential
      $framework = Join-Path $Repo 'Core/Libraries/Framework.psm1'
      $sourceProvider = Join-Path $Repo 'Modules/Dumplings.Plugins/Plugins/Source.Core/Libraries/Source/SourceProvider.psm1'
      $invoke = {
        param ($Framework, $SourceProvider, $Binding, $Scope)
        $ErrorActionPreference = 'Stop'
        Import-Module $Framework
        Import-Module $SourceProvider
        $Global:DumplingsSecret = @{ GiteeToken = 'offline-conflicting-global' }
        Invoke-DumplingsTaskSource -Binding $Binding -Scope $Scope
      }
      $null = $worker.AddScript($invoke.ToString()).AddArgument($framework).AddArgument($sourceProvider).AddArgument($fixture.Binding).AddArgument($RunScope)
      $release = $worker.Invoke()
      $worker.HadErrors | Should -BeFalse
      $release.Count | Should -Be 1
      ($release[0] | ConvertTo-Json -Depth 10 -Compress) | Should -BeExactly (($Feed | ConvertFrom-Json) | ConvertTo-Json -Depth 10 -Compress)
      $fixture.Handler.Requests | Should -Be 1
    } finally {
      $worker.Dispose()
      $runtime.Dispose()
    }
  }

  It 'rejects a missing named credential at Core preflight before making a request' {
    $handler = [GiteeReleaseFixtureHandler]::new($Uri, $Feed)
    $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'providers:register' -Context @{ Registry = $Context.Registry; Scope = $Context.Scope; HttpClient = ([Net.Http.HttpClient]::new($handler)); CredentialProviderId = 'fixture.missing' }
    $Registry.Seal()
    { Resolve-DumplingsTaskSource -Registry $Registry -TaskName 'CTerm.CTerm' -Source $Source } | Should -Throw '*fixture.missing*credential.token*'
    $handler.Requests | Should -Be 0
  }

  It 'rejects a malformed injected credential without sending or including its value in diagnostics' {
    $credential = New-DumplingsTokenCredential -Token ([Net.NetworkCredential]::new('', 'invalid injected-diagnostic-canary').SecurePassword)
    $RunScope.Own($credential)
    $Registry.Register('credential.token', 'fixture.invalid', $credential)
    $fixture = New-GiteeFixtureBinding -Body $Feed -CredentialProviderId 'fixture.invalid'
    $failure = { Invoke-DumplingsTaskSource -Binding $fixture.Binding -Scope $RunScope } | Should -Throw '*requires a valid GiteeToken*' -PassThru
    ($failure | Out-String) | Should -Not -Match 'injected-diagnostic-canary|offline-gitee-test-token'
    $fixture.Handler.Requests | Should -Be 0
  }

  It 'rejects an API redirect instead of treating it as a release' {
    $fixture = New-GiteeFixtureBinding $Feed Redirect
    { Invoke-DumplingsTaskSource -Binding $fixture.Binding -Scope $RunScope } | Should -Throw '*302*'
    $fixture.Handler.Requests | Should -Be 1
  }

  It 'surfaces <Status> as a request failure' -ForEach @(
    @{ Status = 'Unauthorized'; Code = 401 }
    @{ Status = 'NotFound'; Code = 404 }
  ) {
    $fixture = New-GiteeFixtureBinding '' $Status
    $failure = { Invoke-DumplingsTaskSource -Binding $fixture.Binding -Scope $RunScope } | Should -Throw "*$Code*" -PassThru
    ($failure | Out-String) | Should -Not -Match 'offline-gitee-test-token'
    $fixture.Handler.Requests | Should -Be 1
  }
}
