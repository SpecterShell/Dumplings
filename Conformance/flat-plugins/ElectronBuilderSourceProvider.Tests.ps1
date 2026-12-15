#Requires -Version 7.6
# SPDX-License-Identifier: MIT

Describe 'Staged electron-builder source provider' {
  BeforeAll {
    $Repo = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '../..')).FullName
    Import-Module (Join-Path $Repo 'Core/Libraries/Framework.psm1') -ErrorAction Stop
    Import-Module (Join-Path $Repo 'Modules/Dumplings.Plugins/Plugins/Source.Core/Libraries/Source/SourceProvider.psm1') -ErrorAction Stop
    Import-Module (Join-Path $Repo 'Core/Libraries/PluginRuntime.psm1') -ErrorAction Stop
    . (Join-Path $PSScriptRoot 'Support/Assert-FeedSourceReplayParity.ps1')

    $Stage = & (Join-Path $Repo 'Utilities/Testing/New-DumplingsPluginStage.ps1') `
      -Destination (Join-Path $TestDrive 'electron builder stage') -Plugin 'Source.ElectronBuilder'
    $Relocated = Join-Path $TestDrive 'relocated electron builder stage'
    Move-Item -LiteralPath $Stage.FullName -Destination $Relocated
    $StageOutput = @(. (Join-Path $Relocated 'Import-Plugins.ps1'))
    $Modules = Join-Path $Relocated 'Plugins'
    $PluginRoot = Join-Path $Modules 'Source.ElectronBuilder'
    $RuntimePath = Join-Path $PluginRoot 'Runtime.ps1'
    $Def = & $RuntimePath
    $Def.Id = 'Source.ElectronBuilder'
    $PluginRuntime = Start-DumplingsPluginRuntime -Plugin @($Def)
    $Fixture = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Source.ElectronBuilder/Fixtures/latest.yml'))
    $FeedUri = 'https://updates.example.invalid/desktop/latest.yml?channel=stable'

    if (-not ('Dumplings.Conformance.ElectronBuilderFixtureHandler' -as [type])) {
      Add-Type -TypeDefinition @'
using System.Net;
using System.Net.Http;
using System.Threading;
using System.Threading.Tasks;

namespace Dumplings.Conformance {
  public sealed class ElectronBuilderFixtureHandler : HttpMessageHandler {
    private readonly string content;
    public string RequestedUri { get; private set; }
    public string Method { get; private set; }
    public int RequestCount { get; private set; }
    public HttpStatusCode Status { get; set; } = HttpStatusCode.OK;
    public bool IsDisposed { get; private set; }

    public ElectronBuilderFixtureHandler(string content) { this.content = content; }

    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token) {
      RequestedUri = request.RequestUri.AbsoluteUri;
      Method = request.Method.Method;
      RequestCount++;
      return Task.FromResult(new HttpResponseMessage(Status) { Content = new StringContent(content) });
    }

    protected override void Dispose(bool disposing) {
      IsDisposed = true;
      base.Dispose(disposing);
    }
  }
}
'@ -ErrorAction Stop
    }
  }

  BeforeEach {
    $Registry = [Dumplings.Core.ProviderRegistry]::new()
    $RunScope = [Dumplings.Core.ResourceScope]::new('electron-builder conformance')
    $Context = @{ Registry = $Registry; Scope = $RunScope }
    $Source = @{ Provider = 'electron-builder'; Options = @{ Uri = $FeedUri } }
  }

  AfterEach {
    try { $RunScope.Dispose() } finally { $Registry.Dispose() }
  }

  It 'registers just the selected staged provider and owns the default typed HTTP service' {
    $StageOutput.Count | Should -Be 0
    (Get-ChildItem -LiteralPath $Modules -Directory).Name | Sort-Object | Should -Be @('Content.ElectronBuilderFeed', 'Network.Http', 'Source.Core', 'Source.ElectronBuilder')
    Get-ChildItem -LiteralPath $Modules -Recurse -File -Filter 'NSIS.psm1' | Should -BeNullOrEmpty
    foreach ($Name in 'ConvertFrom-ElectronBuilderUpdateFeed', 'ConvertFrom-ElectronBuilderLatestYaml') {
      (Get-Command $Name).Module.Path | Should -Be (Join-Path $Modules 'Content.ElectronBuilderFeed/Libraries/Data/ElectronBuilderFeed.psm1')
    }
    $PluginRuntime.Realm.GetSyncHookSteps('providers:register').Length | Should -Be 1
    $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'providers:register' -Context $Context
    $Registry.Seal()

    $Binding = Resolve-DumplingsTaskSource -Registry $Registry -TaskName 'Adobe.WorkfrontProof' -Source $Source
    $Binding.ScriptPath | Should -Be (Join-Path $PluginRoot 'Libraries/Read-ElectronBuilder.ps1')
    $Binding.Services.Count | Should -Be 1
    $Client = $Binding.Services['http']
    $Client | Should -BeOfType ([Net.Http.HttpClient])
    $RunScope.Dispose()
    $DisposalError = { $Client.CancelPendingRequests() } | Should -Throw -PassThru
    $DisposalError.Exception.InnerException | Should -BeOfType ([ObjectDisposedException])
  }

  It 'matches the existing converter and Adobe-style installer selection without network or an installer worker' {
    $CommandPatterns = 'Get-NSISInf?', 'ConvertFrom-ElectronBuilderUpdateFee?', 'ConvertFrom-Yam?'
    $OriginalCommands = (Get-Command $CommandPatterns -ListImported | ForEach-Object { $_.Module.Path }) -join "`n"
    $OriginalPackageModules = (Get-Module PackageModule | ForEach-Object Path) -join "`n"
    $Handler = [Dumplings.Conformance.ElectronBuilderFixtureHandler]::new($Fixture)
    $Client = [Net.Http.HttpClient]::new($Handler)
    $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'providers:register' -Context @{ Registry = $Context.Registry; Scope = $Context.Scope; HttpClient = $Client }
    $Registry.Seal()
    $Binding = Resolve-DumplingsTaskSource -Registry $Registry -TaskName 'Adobe.WorkfrontProof' -Source $Source
    [object]::ReferenceEquals($Client, $Binding.Services['http']) | Should -BeTrue

    $TaskScope = $RunScope.CreateChild('Adobe.WorkfrontProof')
    try { $Release = @(Invoke-DumplingsTaskSource -Binding $Binding -Scope $TaskScope) }
    finally { $TaskScope.Dispose() }
    $Handler.IsDisposed | Should -BeFalse
    $Handler.RequestCount | Should -Be 1
    $Handler.RequestedUri | Should -BeExactly $FeedUri
    $Handler.Method | Should -BeExactly 'GET'
    ((Get-Module PackageModule | ForEach-Object Path) -join "`n") | Should -BeExactly $OriginalPackageModules
    ((Get-Command $CommandPatterns -ListImported | ForEach-Object { $_.Module.Path }) -join "`n") | Should -BeExactly $OriginalCommands

    $Reference = & {
      Import-Module -Name powershell-yaml -RequiredVersion 0.4.12 -Scope Local -ErrorAction Stop
      $ConverterPath = Join-Path $Repo 'Modules/Dumplings.Plugins/Plugins/Content.ElectronBuilderFeed/Libraries/Data/ElectronBuilderFeed.psm1'
      $Converter = Import-Module $ConverterPath -Scope Local -PassThru -ErrorAction Stop
      $LegacyFeed = $Fixture | ConvertFrom-Yaml
      [pscustomobject]@{
        Converted   = & $Converter { param($Text) $Text | ConvertFrom-ElectronBuilderUpdateFeed } $Fixture
        Version     = $LegacyFeed.version
        Asset       = $LegacyFeed.files[0].url
        ReleaseTime = $LegacyFeed.releaseDate | Get-Date -AsUTC
      }
    }
    $Release.Count | Should -Be 1
    ($Release[0] | ConvertTo-Json -Depth 6 -Compress) | Should -BeExactly ($Reference.Converted | ConvertTo-Json -Depth 6 -Compress)
    $Release[0].Version | Should -BeExactly $Reference.Version
    ($Release[0].ReleaseDate | Get-Date -AsUTC) | Should -Be $Reference.ReleaseTime

    & {
      Import-Module (Join-Path $Repo 'Modules/Dumplings.Plugins/Plugins/Network.Web/Libraries/Networking/Web.psm1') -Scope Local -ErrorAction Stop
      $LegacyUrl = Join-Uri ([uri]::new([uri]$FeedUri, '.')) $Reference.Asset
      $AssetUrls = @(foreach ($Asset in $Release[0].Files) { [uri]::new([uri]$FeedUri, $Asset.Url).AbsoluteUri })
      $AssetUrls[0] | Should -BeExactly $LegacyUrl
      $AssetUrls | Should -Be @('https://updates.example.invalid/desktop/Proof%20Desktop-4.8.2-x64.exe', 'https://assets.example.invalid/Proof-4.8.2-arm64.exe')
    }
    $RunScope.Dispose()
    $Handler.IsDisposed | Should -BeTrue
  }

  It 'returns the same complete release through the checkout and relocated readers' {
    Assert-FeedSourceReplayParity $Repo Source.ElectronBuilder $RuntimePath $Source {
      [Dumplings.Conformance.ElectronBuilderFixtureHandler]::new($Fixture)
    }
  }

  It 'discovers the checkout source runtimes and resolves both providers in the same sealed registry' {
    $SourceOwners = @('Source.GitHubRelease', 'Source.ElectronBuilder')
    $Plugins = Join-Path $Repo 'Modules/Dumplings.Plugins/Plugins'
    $NetworkPath = Join-Path $Plugins 'Network.GitHub/Network.GitHub.psm1'
    Import-Module -Name $NetworkPath -Global -ErrorAction Stop
    Import-Module -Name (Join-Path $Plugins 'Source.GitHubRelease/Source.GitHubRelease.psm1') -Global -ErrorAction Stop
    $Definitions = @(foreach ($Owner in $SourceOwners) {
        $OwnerDir = Join-Path $Plugins $Owner
        $Def = & (Join-Path $OwnerDir 'Runtime.ps1')
        $Def.Id = $Owner
        $DefaultsPath = Join-Path $OwnerDir 'Defaults.psd1'
        if (Test-Path -LiteralPath $DefaultsPath -PathType Leaf) {
          $Def.Config = Import-PowerShellDataFile -LiteralPath $DefaultsPath
        }
        $Def
      })
    $CheckoutRuntime = Start-DumplingsPluginRuntime -Plugin $Definitions
    try {
      $CheckoutRuntime.Realm.GetSyncHookSteps('providers:register').Length | Should -Be 2
      $null = Invoke-DumplingsPluginHook -Runtime $CheckoutRuntime -Name 'providers:register' -Context $Context
    } finally {
      $CheckoutRuntime.Dispose()
    }
    $Registry.Seal()

    $Electron = Resolve-DumplingsTaskSource -Registry $Registry -TaskName 'Adobe.WorkfrontProof' -Source $Source
    $GitHub = Resolve-DumplingsTaskSource -Registry $Registry -TaskName 'Test.Release' -Source @{
      Provider = 'github-release'
      Options  = @{ Repository = 'example/tool' }
    }
    $Electron.ScriptPath | Should -Be (Join-Path $Plugins 'Source.ElectronBuilder/Libraries/Read-ElectronBuilder.ps1')
    $Electron.Services.Count | Should -Be 1
    $Electron.Services['http'] | Should -BeOfType ([Net.Http.HttpClient])
    $GitHub.ScriptPath | Should -Be (Join-Path $Plugins 'Source.GitHubRelease/Libraries/Read-GitHubRelease.ps1')
    $GitHub.Services.Count | Should -Be 1
    $GitHub.Services['github-api'] | Should -Be (Join-Path $Plugins 'Network.GitHub/Network.GitHub.psm1')
  }

  It 'rejects <Case> before any request' -ForEach @(
    @{ Case = 'a missing URI'; Options = @{}; Message = '*single option*' }
    @{ Case = 'an unknown option'; Options = @{ Uri = 'https://updates.example.invalid/latest.yml'; Channel = 'stable' }; Message = '*single option*' }
    @{ Case = 'a relative URI'; Options = @{ Uri = 'latest.yml' }; Message = '*absolute HTTP(S)*' }
    @{ Case = 'a local file URI'; Options = @{ Uri = 'file:///latest.yml' }; Message = '*absolute HTTP(S)*' }
    @{ Case = 'a URI with credentials'; Options = @{ Uri = 'https://user:pass@updates.example.invalid/latest.yml' }; Message = '*without credentials*' }
  ) {
    $Handler = [Dumplings.Conformance.ElectronBuilderFixtureHandler]::new($Fixture)
    $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'providers:register' -Context @{ Registry = $Context.Registry; Scope = $Context.Scope; HttpClient = ([Net.Http.HttpClient]::new($Handler)) }
    $Registry.Seal()
    $Source.Options = $Options
    { Resolve-DumplingsTaskSource -Registry $Registry -TaskName 'Adobe.WorkfrontProof' -Source $Source } | Should -Throw $Message
    $Handler.RequestCount | Should -Be 0
  }

  It 'surfaces a failed feed request without returning a release' {
    $Handler = [Dumplings.Conformance.ElectronBuilderFixtureHandler]::new($Fixture)
    $Handler.Status = [Net.HttpStatusCode]::NotFound
    $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'providers:register' -Context @{ Registry = $Context.Registry; Scope = $Context.Scope; HttpClient = ([Net.Http.HttpClient]::new($Handler)) }
    $Registry.Seal()
    $Binding = Resolve-DumplingsTaskSource -Registry $Registry -TaskName 'Adobe.WorkfrontProof' -Source $Source

    { Invoke-DumplingsTaskSource -Binding $Binding -Scope $RunScope } | Should -Throw '*404*'
    $Handler.RequestCount | Should -Be 1
  }
}
