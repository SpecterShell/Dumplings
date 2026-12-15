#Requires -Version 7.6

Describe 'Standalone GitHub release source owner' -Tag Unit {
  BeforeAll {
    $Root = (Resolve-Path -LiteralPath "$PSScriptRoot/../..").Path
    $Build = Join-Path $Root 'Utilities/Testing/New-DumplingsPluginStage.ps1'
    $Assembled = & $Build -Plugin Source.GitHubRelease -Destination (Join-Path $TestDrive 'release installation')
    $Stage = Join-Path $TestDrive 'relocated GitHub source'
    Move-Item -LiteralPath $Assembled.FullName -Destination $Stage
    $Modules = Join-Path $Stage 'Plugins'
  }

  It 'installs only the source closure and leaves its upstream implementations byte-identical' {
    (Get-ChildItem -Directory -LiteralPath $Modules).Name | Sort-Object | Should -Be @('Credentials.Token', 'Network.GitHub', 'Network.Http', 'Source.Core', 'Source.GitHubRelease')
    $Files = @{
      'Network.GitHub/Network.GitHub.psm1'                           = 'Plugins/Network.GitHub/Network.GitHub.psm1'
      'Source.GitHubRelease/Runtime.ps1'                             = 'Plugins/Source.GitHubRelease/Runtime.ps1'
      'Source.GitHubRelease/Libraries/Read-GitHubLatestRelease.ps1'  = 'Plugins/Source.GitHubRelease/Libraries/Read-GitHubLatestRelease.ps1'
      'Source.GitHubRelease/Libraries/Test-GitHubReleaseOptions.ps1' = 'Plugins/Source.GitHubRelease/Libraries/Test-GitHubReleaseOptions.ps1'
    }
    foreach ($Pair in $Files.GetEnumerator()) {
      (Get-FileHash -LiteralPath "$Modules/$($Pair.Key)").Hash | Should -BeExactly (Get-FileHash -LiteralPath "$Root/Modules/Dumplings.Plugins/$($Pair.Value)").Hash
    }
    $ClientPath = Join-Path $Modules 'Network.GitHub/Network.GitHub.psm1'
    $Client = Import-Module -Name $ClientPath -Scope Local -PassThru -ErrorAction Stop
    $Client.ExportedCommands.Keys | Should -BeExactly 'Invoke-GitHubApi'
    (Get-Command 'Network.GitHub\Invoke-GitHubApi' -ErrorAction Stop).Module.Path | Should -BeExactly $ClientPath
  }

  It 'refuses to overwrite a previous stage or put plugins in live discovery' {
    { & $Build -Plugin Source.GitHubRelease -Destination $Stage } | Should -Throw '*already exists*'
    { & $Build -Plugin Source.GitHubRelease -Destination "$Root/Modules/Dumplings.Plugins/Plugins/Conformance.InvalidDestination" } |
      Should -Throw '*outside the source plugin stores*'
  }

  It 'binds and invokes the real <Layout> client without HTTP or the umbrella module' -ForEach @(
    @{ Layout = 'checkout' }
    @{ Layout = 'staged' }
  ) {
    $PluginRoot = if ($Layout -eq 'checkout') { Join-Path $Root 'Modules/Dumplings.Plugins/Plugins' } else { $Modules }
    $Output = pwsh -NoProfile -NonInteractive -Command {
      param ($PluginRoot, $Framework, $PluginRuntimeModule)
      $ErrorActionPreference = 'Stop'
      # A whitespace token exercises the real client's fail-closed path before HTTP.
      $env:GH_DUMPLINGS_TOKEN = ' '
      function global:Invoke-GitHubApi { throw 'Reader used the ambient command.' }
      Import-Module $Framework
      Import-Module (Join-Path $PluginRoot 'Source.Core/Libraries/Source/SourceProvider.psm1')
      Import-Module $PluginRuntimeModule
      $Registry = [Dumplings.Core.ProviderRegistry]::new()
      $Scope = [Dumplings.Core.ResourceScope]::new('standalone source')
      $ProviderRoot = Join-Path $PluginRoot 'Source.GitHubRelease'
      $NetworkPath = Join-Path $PluginRoot 'Network.GitHub/Network.GitHub.psm1'
      Import-Module -Name $NetworkPath -Global -ErrorAction Stop
      Import-Module -Name (Join-Path $ProviderRoot 'Source.GitHubRelease.psm1') -Global -ErrorAction Stop
      $Def = & (Join-Path $ProviderRoot 'Runtime.ps1')
      $Def.Id = 'Source.GitHubRelease'
      $Def.Config = Import-PowerShellDataFile -LiteralPath (Join-Path $ProviderRoot 'Defaults.psd1')
      $PluginRuntime = Start-DumplingsPluginRuntime -Plugin @($Def)
      try {
        $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'providers:register' -Context @{ Registry = $Registry }
        $Registry.Seal()
        $Config = @{ Provider = 'github-release'; Options = @{ Repository = 'qyzhg/prism' } }
        $Binding = Resolve-DumplingsTaskSource -Registry $Registry -TaskName 'qyzhg.Prism' -Source $Config
        $Descriptor = $Registry.Resolve('source', 'github-release')
        if ($Binding.ScriptPath -ne (Join-Path $ProviderRoot 'Libraries/Read-GitHubRelease.ps1') -or
          $Descriptor.ValidateOptionsPath -ne (Join-Path $ProviderRoot 'Libraries/Test-GitHubReleaseOptions.ps1') -or
          $Binding.Services.Count -ne 1 -or
          $Binding.Services['github-api'] -ne (Join-Path $PluginRoot 'Network.GitHub/Network.GitHub.psm1')) {
          throw 'Resolved the wrong reader, validator, or client.'
        }
        try {
          $null = Invoke-DumplingsTaskSource -Binding $Binding -Scope $Scope
          throw 'The request unexpectedly succeeded.'
        } catch {
          if ($_.Exception.Message -notlike '*GitHub API token is empty*') { throw }
        }
        if (Get-Module -All -Name PackageModule, InstallerParsers) { throw 'An umbrella module was loaded.' }
        'Bound client invoked without HTTP'
      } finally {
        $PluginRuntime.Dispose()
        $Scope.Dispose()
        $Registry.Dispose()
      }
    } -args $PluginRoot, "$Root/Core/Libraries/Framework.psm1", "$Root/Core/Libraries/PluginRuntime.psm1" 2>&1
    $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
    $Output | Should -Contain 'Bound client invoked without HTTP'
  }
}
