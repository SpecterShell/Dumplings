#Requires -Version 7.6
# SPDX-License-Identifier: MIT

Describe 'Source owner store parity' -Tag Offline {
  BeforeAll {
    $Root = (Resolve-Path -LiteralPath "$PSScriptRoot/../..").ProviderPath
    $Build = Join-Path $Root 'Utilities/Testing/New-DumplingsPluginStage.ps1'
    $FileMap = Join-Path $PSScriptRoot 'Support/Get-StoreOwnerFileMap.ps1'
    $CheckoutPlugins = Join-Path $Root 'Modules/Dumplings.Plugins/Plugins'
    $Sources = @(
      'Source.AtomGitRelease', 'Source.CodebergRelease', 'Source.ElectronBuilder', 'Source.GiteeRelease',
      'Source.GitHubRelease', 'Source.GitLabRelease', 'Source.Sparkle', 'Source.SquirrelReleases', 'Source.TauriUpdater'
    )
    $Stage = & $Build -Destination "$TestDrive/initial source stage" -Plugin $Sources
    $Relocated = Join-Path $TestDrive 'relocated source stage'
    Move-Item -LiteralPath $Stage.FullName -Destination $Relocated
    $Modules = Join-Path $Relocated 'Plugins'
    Import-Module "$Relocated/PluginLayout.psm1" -ErrorAction Stop
    Import-Module "$Root/Core/Libraries/PluginStore.psm1" -ErrorAction Stop
    $Layout = Read-DumplingsPluginStore -Path $Relocated

    Import-Module "$Root/Core/Libraries/Framework.psm1" -ErrorAction Stop
    Import-Module "$Root/Modules/Dumplings.Plugins/Plugins/Source.Core/Libraries/Source/SourceProvider.psm1" -ErrorAction Stop
    Import-Module "$Root/Core/Libraries/PluginRuntime.psm1" -ErrorAction Stop
    foreach ($Family in 'Codeberg', 'Gitee', 'GitLab') {
      if (-not ("${Family}ReleaseFixtureHandler" -as [type])) {
        Add-Type -Path "$PSScriptRoot/Source.${Family}Release/${Family}ReleaseFixtureHandler.cs"
      }
    }
  }

  It 'includes each source once and preserves its owner-relative paths and content' {
    $SortedSources = @($Sources)
    [array]::Sort($SortedSources, [StringComparer]::Ordinal)
    # Source.Core is a dependency of every Source.* plugin, so it precedes all Source.* entries.
    $ExpectedOrder = @('Content.ElectronBuilderFeed', 'Credentials.Token', 'Network.Http', 'Network.GitHub', 'Source.Core') + $SortedSources
    $Layout.Order | Should -Be $ExpectedOrder
    $Layout.Plugins['Source.GitHubRelease'].Requires | Should -Be @('Source.Core', 'Credentials.Token', 'Network.GitHub')
    $Layout.Plugins['Source.GiteeRelease'].Requires | Should -Be @('Source.Core', 'Credentials.Token', 'Network.Http')
    $Layout.Plugins['Source.ElectronBuilder'].Requires | Should -Be @('Source.Core', 'Content.ElectronBuilderFeed', 'Network.Http')
    foreach ($Id in $Layout.Order) {
      (& $FileMap "$Modules/$Id" -IncludeDevelopment) | Should -BeExactly (& $FileMap "$CheckoutPlugins/$Id")
    }
  }

  It 'rejects <Problem> before exporting the source store' -ForEach @(
    @{ Problem = 'an escaping module path'; Modules = "@('../private.psm1')"; Dependencies = '@()'; Message = '*Invalid plugin-relative path*' }
    @{ Problem = 'a repeated module'; Modules = "@('Reader.psm1', 'Reader.psm1')"; Dependencies = '@()'; Message = '*requires distinct nonempty strings*' }
    @{ Problem = 'a missing module'; Modules = "@('Missing.psm1')"; Dependencies = '@()'; Message = "*missing 'Missing.psm1'*" }
    @{ Problem = 'a scalar dependency'; Modules = "@('Reader.psm1')"; Dependencies = "'Content.Feed'"; Message = '*Dependencies*must be an array*' }
    @{ Problem = 'a malformed dependency'; Modules = "@('Reader.psm1')"; Dependencies = "@('../Content.Feed')"; Message = '*Invalid plugin dependency*' }
  ) {
    $FixtureRoot = Join-Path $TestDrive $Problem
    $Owner = [IO.Directory]::CreateDirectory("$FixtureRoot/store/Plugins/Source.Test").FullName
    @"
@{
  Id = 'Source.Test'
  Version = '1.0.0'
  Description = 'Source export fixture.'
  License = 'MIT'
  PowerShellVersion = '7.6'
  Dependencies = $Dependencies
  Modules = $Modules
}
"@ | Set-Content -LiteralPath "$Owner/Plugin.psd1"
    'throw "Export must not execute the source."' | Set-Content -LiteralPath "$Owner/Reader.psm1"
    foreach ($File in 'README.md', 'LICENSE') { 'Fixture' | Set-Content -LiteralPath "$Owner/$File" }
    { Export-DumplingsPluginStore -StorePath "$FixtureRoot/store" -Plugin Source.Test -DestinationPath "$FixtureRoot/export" } | Should -Throw $Message
    Test-Path -LiteralPath "$FixtureRoot/export" | Should -BeFalse
  }

  It 'replays the same <Family> release through checkout and relocated lifecycle registration' -ForEach @(
    @{
      Family = 'AtomGit'; Provider = 'atomgit-release'; Options = @{ Repository = 'atomgit_atomcode/atomcode' }
      Handler = 'GitLab'; Uri = 'https://api.atomgit.com/api/v5/repos/atomgit_atomcode/atomcode/releases/latest'; Fixture = 'atomcode-atomgit-release'
    }
    @{
      Family = 'Codeberg'; Provider = 'codeberg-release'; Options = @{ Repository = 'librewolf/bsys6' }
      Handler = 'Codeberg'; Uri = 'https://codeberg.org/api/v1/repos/librewolf/bsys6/releases/latest'; Fixture = 'librewolf-codeberg-release'
    }
    @{
      Family = 'Gitee'; Provider = 'gitee-release'; Options = @{ Repository = 'devcpp/cterm' }
      Handler = 'Gitee'; Uri = 'https://gitee.com/api/v5/repos/devcpp/cterm/releases/latest'; Fixture = 'cterm-gitee-release'
    }
    @{
      Family = 'GitLab'; Provider = 'gitlab-release'; Options = @{ ProjectId = 4207231 }
      Handler = 'GitLab'; Uri = 'https://gitlab.com/api/v4/projects/4207231/releases/permalink/latest'; Fixture = 'graphviz-gitlab-release'
    }
  ) {
    $Body = Get-Content -LiteralPath "$Root/Conformance/task-migrations/$Fixture/latest.json" -Raw
    $Expected = $Body | ConvertFrom-Json | ConvertTo-Json -Depth 40 -Compress
    $PreviousSecret = Get-Variable -Scope Global -Name DumplingsSecret -ErrorAction Ignore
    $PreviousValue = $PreviousSecret.Value
    try {
      $Global:DumplingsSecret = @{ GiteeToken = 'offline-gitee-test-token' }
      foreach ($Location in @(
          @{ Root = $CheckoutPlugins }
          @{ Root = $Modules }
        )) {
        $Owner = "Source.${Family}Release"
        $ProviderRoot = Join-Path $Location.Root $Owner
        $RuntimePath = Join-Path $ProviderRoot 'Runtime.ps1'
        Test-Path -LiteralPath $RuntimePath -PathType Leaf | Should -BeTrue
        $Def = & $RuntimePath
        $Def.Id = $Owner
        $PluginRuntime = Start-DumplingsPluginRuntime -Plugin @($Def)
        $Registry = [Dumplings.Core.ProviderRegistry]::new()
        $Scope = [Dumplings.Core.ResourceScope]::new('source recipe parity')
        $FixtureHandler = New-Object -TypeName "${Handler}ReleaseFixtureHandler" -ArgumentList $Uri, $Body
        $Client = [Net.Http.HttpClient]::new($FixtureHandler)
        try {
          $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'providers:register' -Context @{ Registry = $Registry; Scope = $Scope; HttpClient = $Client }
          $Registry.Seal()
          $Binding = Resolve-DumplingsTaskSource -Registry $Registry -TaskName 'Offline.Source' -Source @{ Provider = $Provider; Options = $Options }
          $Binding.ScriptPath | Should -BeExactly (Join-Path $ProviderRoot "Libraries/Read-${Family}Release.ps1")
          $Binding.Services['http'] | Should -Be $Client
          $Release = Invoke-DumplingsTaskSource -Binding $Binding -Scope $Scope
          ($Release | ConvertTo-Json -Depth 40 -Compress) | Should -BeExactly $Expected
          $FixtureHandler.Requests | Should -Be 1
        } finally {
          $PluginRuntime.Dispose()
          $Scope.Dispose()
          $Registry.Dispose()
        }
        $FixtureHandler.IsDisposed | Should -BeTrue
      }
    } finally {
      if ($PreviousSecret) { $Global:DumplingsSecret = $PreviousValue }
      else { Remove-Variable -Scope Global -Name DumplingsSecret -ErrorAction Ignore }
    }
  }
}
