#Requires -Version 7.6
# SPDX-License-Identifier: MIT

Describe 'Manifest update with injected staged services' -Tag Offline -Skip:(-not $IsWindows) {
  It 'reads and updates a model without the checkout bootstrap or repository writes' {
    $root = (Get-Item "$PSScriptRoot/../..").FullName
    $built = & "$root/Utilities/Testing/New-DumplingsPluginStage.ps1" -Destination "$TestDrive/build" -Plugin WinGet.Update, WinGet.Repository.Local -IncludeCore
    $stage = Join-Path $TestDrive 'relocated updater'
    [IO.Directory]::Move($built.FullName, $stage)
    $fixtures = Join-Path $TestDrive 'manifests'
    Copy-Item -LiteralPath "$root/Conformance/task-migrations/cterm-gitee-release/reference/manifests" -Destination $fixtures -Recurse
    $before = @(Get-ChildItem $fixtures -File -Recurse | Sort-Object FullName | Get-FileHash).Hash
    $before | Should -HaveCount 4
    $preset = Join-Path $TestDrive 'offline.yaml'
    @'
- id: disk
  name: WinGet.Repository.Local
- id: schema
  name: WinGet.Manifest
- id: engine
  name: WinGet.Update
- id: preview
  name: Preview
  bind:
    winget.repository.read: disk
    WinGet.Manifest: schema
    WinGet.Update: engine
'@ | Set-Content -LiteralPath $preset

    # MSI assemblies are held by the loader until process exit. Release them before Pester removes the stage.
    $json = & "$PSHOME/pwsh.exe" -NoProfile -NonInteractive -Command {
      param($stage, $fixtures, $preset)
      $ErrorActionPreference = 'Stop'
      Import-Module "$stage/PluginLayout.psm1"
      $null = & "$stage/Import-Plugins.ps1" -Plugin WinGet.Repository.Local, WinGet.Update -Runtime
      if (Get-Module PackageModule, WinGetSubmission) { throw 'Unexpected checkout or submission module.' }
      $preview = @{
        Id = 'Preview'; Requires = @{ 'winget.repository.read' = $null; 'WinGet.Manifest' = $null; 'WinGet.Update' = $null }
        Apply = {
          param($context)
          $context.On('preview', {
              param($request, $instance)
              $repo = $instance.Services['winget.repository.read']
              $parse = $instance.Services['WinGet.Manifest']['ConvertFrom-WinGetManifestYaml']
              $update = $instance.Services['WinGet.Update']['Update-WinGetManifest']
              $listing = $repo.GetVersions($request.Id)
              if ($listing.Status -cne 'Found') { throw "Unexpected version listing status: $($listing.Status)" }
              $read = $repo.ReadManifests($request.Id, $listing.Versions[-1], $listing.Snapshot)
              if ($read.Status -cne 'Found') { throw "Unexpected manifest read status: $($read.Status)" }
              $model = & $parse -Content $read.Documents
              & $update -Manifest $model -PackageVersion $request.Version -InstallerEntries $request.InstallerEntries -InstallerAcquisitionPolicy CachedOnly -SkipInstallerAnalysis -Logger { }
            })
        }
      }
      $catalog = @(
        $preview
        New-WinGetLocalRepositoryDefinition -Path $fixtures -ManifestPath ''
        New-DumplingsPluginServiceDefinition "$stage" 'WinGet.Manifest'
        New-DumplingsPluginServiceDefinition "$stage" 'WinGet.Update'
      )
      $runtime = Start-DumplingsPluginRuntime -Plugin @(Read-DumplingsPluginPreset $preset $catalog)
      try {
        $request = @{ Id = 'CTerm.CTerm'; Version = '4.1.3'; InstallerEntries = @(@{ InstallerUrl = 'https://example.invalid/CTerm-4.1.3.exe'; InstallerSha256 = 'B' * 64; ReleaseDate = '2026-12-04' }) }
        $result = Invoke-DumplingsPluginHook -Runtime $runtime -Name 'preview' -Mode Bail -Context $request
        [ordered]@{ Id = $result.PackageIdentifier; Version = $result.PackageVersion; Installers = $result.Installers.Count; Url = $result.Installers[0].InstallerUrl; Hash = $result.Installers[0].InstallerSha256; Locales = @($result.Localizations).Count } | ConvertTo-Json -Compress
      } finally { $runtime.Dispose() }
    } -args $stage, $fixtures, $preset
    $LASTEXITCODE | Should -Be 0
    $result = $json | ConvertFrom-Json
    $result.Id | Should -BeExactly 'CTerm.CTerm'
    $result.Version | Should -BeExactly '4.1.3'
    $result.Installers | Should -Be 1
    $result.Url | Should -BeExactly 'https://example.invalid/CTerm-4.1.3.exe'
    $result.Hash | Should -BeExactly ('B' * 64)
    $result.Locales | Should -Be 1
    @(Get-ChildItem $fixtures -File -Recurse | Sort-Object FullName | Get-FileHash).Hash | Should -Be $before
  }

  It 'uses isolated preset revisions for actual updates despite an invalid ambient preference' {
    $Root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
    $Stage = (& "$Root/Utilities/Testing/New-DumplingsPluginStage.ps1" -Destination "$TestDrive/version stage" -Plugin WinGet.Update -IncludeCore).FullName
    $Preset = Join-Path $TestDrive 'versions.yaml'
    @'
- id: engine
  name: WinGet.Update
- id: older
  name: Preview
  config:
    Hook: older
    ManifestVersion: 1.12.0
  bind:
    WinGet.Update: engine
- id: current
  name: Preview
  config:
    Hook: current
    ManifestVersion: 1.28.0
  bind:
    WinGet.Update: engine
'@ | Set-Content -LiteralPath $Preset
    $Json = & "$PSHOME/pwsh.exe" -NoProfile -NonInteractive -Command {
      param($Stage, $Preset)
      $ErrorActionPreference = 'Stop'
      Import-Module "$Stage/PluginLayout.psm1" -ErrorAction Stop
      $null = & "$Stage/Import-Plugins.ps1" -Plugin WinGet.Update -Runtime
      $SourceVersion = (Import-PowerShellDataFile "$Stage/Plugins/WinGet.Manifest/Assets/Data/Configuration.psd1").ManifestVersion
      $Model = New-WinGetManifestModel -PackageIdentifier 'Test.PresetVersion' -PackageVersion '1.0' -ManifestVersion $SourceVersion -InstallerDefaults ([ordered]@{}) -Installers @([ordered]@{
          Architecture = 'x64'; InstallerType = 'portable'; InstallerUrl = 'https://example.test/old.exe'; InstallerSha256 = 'A' * 64; Commands = @('fixture')
        }) -DefaultLocalization ([ordered]@{ PackageLocale = 'en-US'; Publisher = 'Fixture'; PackageName = 'Preset fixture'; License = 'MIT'; ShortDescription = 'Static configuration replay.' })
      $Global:DumplingsPreference = @{ WinGetManifestVersion = 'invalid-ambient-setting' }
      $Preview = @{
        Id = 'Preview'; Requires = @{ 'WinGet.Update' = $null }
        Apply = {
          param($Context, $Config)
          $Version = [string]$Config.ManifestVersion
          $Handler = {
            param($Request, $Instance)
            $Update = $Instance.Services['WinGet.Update']['Update-WinGetManifest']
            $Updated = & $Update -Manifest $Request.Model -ManifestVersion $Version -PackageVersion '2.0' -InstallerEntries @(@{
                InstallerUrl = 'https://example.test/new.exe'; InstallerSha256 = 'B' * 64; ReleaseDate = '2026-12-05'
              }) -InstallerAcquisitionPolicy CachedOnly -SkipInstallerAnalysis -Logger {}
            $Bundle = ConvertTo-WinGetManifestYaml -Manifest $Updated
            [pscustomobject]@{ Version = $Updated.ManifestVersion; Headers = @($Bundle.Version, $Bundle.Installer) + @($Bundle.Locale.Values) }
          }.GetNewClosure()
          $Context.On([string]$Config.Hook, $Handler)
        }
      }
      $Definitions = @($Preview; New-DumplingsPluginServiceDefinition "$Stage" WinGet.Update)
      $Runtime = Start-DumplingsPluginRuntime -Plugin @(Read-DumplingsPluginPreset $Preset $Definitions)
      try {
        $Results = @(foreach ($Name in 'older', 'current', 'older') { Invoke-DumplingsPluginHook -Runtime $Runtime -Name $Name -Mode Bail -Context @{ Model = $Model } })
        [pscustomobject]@{ Results = $Results; Preference = $Global:DumplingsPreference.WinGetManifestVersion; OriginalVersion = $Model.ManifestVersion; SourceVersion = $SourceVersion } | ConvertTo-Json -Depth 8 -Compress
      } finally { $Runtime.Dispose() }
    } -args $Stage, $Preset
    $LASTEXITCODE | Should -Be 0
    $Result = $Json | ConvertFrom-Json
    $Result.Results.Version | Should -BeExactly @('1.12.0', '1.28.0', '1.12.0')
    $Result.Preference | Should -BeExactly 'invalid-ambient-setting'
    $Result.OriginalVersion | Should -BeExactly $Result.SourceVersion
    foreach ($Item in $Result.Results) {
      foreach ($Content in $Item.Headers) { $Content | Should -Match ([regex]::Escape(".$($Item.Version).schema.json")) }
    }
  }

  It 'serializes identical manifests with the default cache and injected parser and downloader' {
    $root = (Get-Item "$PSScriptRoot/../..").FullName
    . "$root/Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1"
    $pin = Import-PowerShellDataFile -LiteralPath (Join-Path $PSScriptRoot 'WinGet.Update/ReplayFixture.psd1')
    $fixture = Resolve-DumplingsTestFixturePath -RelativePath $pin.RelativePath
    if (!(Test-Path -LiteralPath $fixture -PathType Leaf)) { throw "Prepare the pinned Burn fixture from WinGet.Update/ReplayFixture.psd1 before running the offline replay: $fixture" }
    $hash = $pin.Sha256
    (Get-FileHash -LiteralPath $fixture).Hash | Should -BeExactly $hash
    $built = & "$root/Utilities/Testing/New-DumplingsPluginStage.ps1" -Destination "$TestDrive/build-parity" -Plugin WinGet.Update -IncludeCore
    $stage = Join-Path $TestDrive 'relocated installer updater'
    [IO.Directory]::Move($built.FullName, $stage)
    $cache = [IO.Directory]::CreateDirectory((Join-Path $TestDrive 'update cache')).FullName
    $preset = Join-Path $TestDrive 'bound-update.yaml'
    @'
- id: manifests
  name: WinGet.Manifest
- id: engine
  name: WinGet.Update
- id: burn
  name: burn
- id: analysis
  name: WinGet.Analysis
- id: parser
  name: FixtureParser
  bind:
    installer.family: burn
    WinGet.Analysis: analysis
- id: downloader
  name: FixtureDownload
- id: preview
  name: FixturePreview
  bind:
    WinGet.Manifest: manifests
    WinGet.Update: engine
    WinGet.Download: downloader
    WinGet.Update.Parser: parser
'@ | Set-Content -LiteralPath $preset

    $json = & "$PSHOME/pwsh.exe" -NoProfile -NonInteractive -Command {
      param($stage, $fixture, $cache, $preset)
      $ErrorActionPreference = 'Stop'
      $Global:DumplingsCache = $cache
      $env:HTTP_PROXY = $env:HTTPS_PROXY = $env:ALL_PROXY = 'http://127.0.0.1:1'
      $env:NO_PROXY = $null
      Import-Module "$stage/PluginLayout.psm1"
      $null = & "$stage/Import-Plugins.ps1" -Runtime
      if (Get-Module PackageModule, WinGetSubmission) { throw 'Unexpected checkout or submission module.' }
      & (Get-Module WinGetManifestUpdate) {
        function script:Invoke-WinGetInstallerDownload { throw 'The ambient downloader must not run.' }
        function script:Get-WebResponseHeader { throw 'The ambient HTTP header reader must not run.' }
      }

      $calls = @{ Download = 0; Known = 0; Generic = 0; Analyze = 0; ProductCode = $null; ReturnBorrowed = $false; Destinations = [Collections.Generic.List[string]]::new() }
      $downloader = @{
        Id = 'FixtureDownload'; Provides = @('WinGet.Download')
        Apply = {
          param($context)
          $context.Provide('WinGet.Download', @{
              'Invoke-WinGetInstallerDownload' = {
                param([uri]$Uri, [string]$DestinationPath)
                if ($Uri.AbsoluteUri -cne 'https://example.invalid/python-bundle.exe') { throw 'Unexpected download URI.' }
                $calls.Download++
                $calls.Destinations.Add($DestinationPath)
                if ($calls.ReturnBorrowed) { return @{ DestinationPath = $fixture; ResponseHeaders = '' } }
                [IO.File]::Copy($fixture, $DestinationPath, $true)
                @{ DestinationPath = $DestinationPath; ResponseHeaders = "HTTP/1.1 200 OK`r`nLast-Modified: Sat, 11 Jul 2026 00:00:00 GMT`r`n"; FinalUri = $Uri; HttpStatusCode = 200 }
              }.GetNewClosure()
            })
        }.GetNewClosure()
      }
      $parser = @{
        Id = 'FixtureParser'; Requires = @{ 'installer.family' = $null; 'WinGet.Analysis' = $null }; Provides = @('WinGet.Update.Parser')
        Apply = {
          param($context)
          $familyRegistry = New-InstallerFamilyRegistry -Plugin $context.Services['installer.family']
          $analyze = $context.Services['WinGet.Analysis']['Get-WinGetInstallerAnalysis']
          $context.Provide('WinGet.Update.Parser', @{
              ParseKnown   = {
                param($Path, $InstallerType, $Architecture)
                if ($InstallerType -cne 'burn' -or $Architecture -cne 'x64') { throw 'Unexpected known-family request.' }
                $calls.Known++
                $match = Invoke-InstallerFamilyOperation -Registry $familyRegistry -Path $Path -Family burn -Operation Inspect
                if ($match.Applicability -cne 'match' -or $match.DiagnosticKind -or !$match.Result) { throw "Staged Burn inspection did not succeed: $($match.DiagnosticMessage)" }
                $calls.ProductCode = $match.Result.ProductCode
                [pscustomobject]@{
                  ParserName = 'Burn'; DetectedInstallerType = $match.Result.PSObject.Properties['InstallerType'].Value
                  InputObject = @($match.Result); Diagnostics = @($match.Result.PSObject.Properties['Diagnostics'].Value)
                }
              }.GetNewClosure()
              ParseGeneric = { $calls.Generic++; throw 'Unexpected generic inspection.' }.GetNewClosure()
              Analyze      = { param($Path) $calls.Analyze++; & $analyze -Path $Path }.GetNewClosure()
            })
        }.GetNewClosure()
      }
      $preview = @{
        Id = 'FixturePreview'; Requires = @{ 'WinGet.Manifest' = $null; 'WinGet.Update' = $null; 'WinGet.Download' = $null; 'WinGet.Update.Parser' = $null }
        Apply = {
          param($context)
          $context.On('preview', {
              param($request, $instance)
              $update = $instance.Services['WinGet.Update']['Update-WinGetManifest']
              $serialize = $instance.Services['WinGet.Manifest']['ConvertTo-WinGetManifestYaml']
              $arguments = if ($request.Inject) { @{ Services = $instance.Services } } else { @{} }
              $updated = & $update -Manifest $request.Model -PackageVersion '3.14.6' -InstallerEntries $request.Entries -InstallerFiles $request.Files -Logger {} @arguments
              & $serialize -Manifest $updated
            })
        }
      }
      $catalog = @(
        $preview; $downloader; $parser
        New-InstallerFamilyPluginDefinition -Path "$stage/Plugins/Installer.Burn/Installer.Burn.psd1"
        foreach ($plugin in 'WinGet.Manifest', 'WinGet.Update', 'WinGet.Analysis') {
          New-DumplingsPluginServiceDefinition -Path "$stage" -Plugin $plugin
        }
      )
      $runtime = Start-DumplingsPluginRuntime -Plugin @(Read-DumplingsPluginPreset -Path $preset -Catalog $catalog)
      try {
        $url = 'https://example.invalid/python-bundle.exe'
        $oldCode = '{00000000-0000-0000-0000-000000000001}'
        $installer = [ordered]@{ Architecture = 'x64'; InstallerType = 'burn'; InstallerUrl = 'https://example.invalid/previous.exe'; InstallerSha256 = 'A' * 64; ProductCode = $oldCode }
        $locale = [ordered]@{ PackageLocale = 'en-US'; Publisher = 'Python Software Foundation'; PackageName = 'Python'; License = 'PSF'; ShortDescription = 'Offline Burn replay.' }
        $model = New-WinGetManifestModel -PackageIdentifier 'Python.Python.3.14' -PackageVersion '3.14.5' `
          -ManifestVersion '1.28.0' -InstallerDefaults ([ordered]@{}) -Installers @($installer) -DefaultLocalization $locale
        $request = @{ Model = $model; Entries = @(@{ Architecture = 'x64'; InstallerUrl = $url; ReleaseDate = '2026-07-11' }); Files = @{ $url = $fixture }; Inject = $false }
        $baseline = Invoke-DumplingsPluginHook -Runtime $runtime -Name preview -Mode Bail -Context $request
        $request.Inject = $true
        $cached = Invoke-DumplingsPluginHook -Runtime $runtime -Name preview -Mode Bail -Context $request
        $cachedDownloads = $calls.Download
        $request.Files = @{}
        $request.Entries[0].Remove('ReleaseDate')
        $copied = Invoke-DumplingsPluginHook -Runtime $runtime -Name preview -Mode Bail -Context $request
        $calls.ReturnBorrowed = $true
        $rejectedBorrowed = try { $null = Invoke-DumplingsPluginHook -Runtime $runtime -Name preview -Mode Bail -Context $request; $false }
        catch { $_.Exception.Message -like '*updater-owned destination*' }
        [ordered]@{
          Baseline = $baseline; Cached = $cached; Copied = $copied; OldHash = $model.Installers[0].InstallerSha256
          OldCode = $model.Installers[0].ProductCode; ParsedCode = $calls.ProductCode
          CachedDownloads = $cachedDownloads; Downloads = $calls.Download; Known = $calls.Known; Generic = $calls.Generic; Analyze = $calls.Analyze
          RejectedBorrowed = $rejectedBorrowed
          LiveDestinations = @($calls.Destinations.Where({ Test-Path -LiteralPath $_ })).Count
        } | ConvertTo-Json -Depth 10 -Compress
      } finally { $runtime.Dispose() }
    } -args $stage, $fixture, $cache, $preset 2>&1
    $LASTEXITCODE | Should -Be 0 -Because ($json -join "`n")
    $result = $json | ConvertFrom-Json
    foreach ($output in $result.Cached, $result.Copied) {
      $output.Version | Should -BeExactly $result.Baseline.Version
      $output.Installer | Should -BeExactly $result.Baseline.Installer
      $output.Locale.'en-US' | Should -BeExactly $result.Baseline.Locale.'en-US'
    }
    $result.Baseline.Installer | Should -Match "InstallerSha256: $hash"
    $result.ParsedCode | Should -Not -BeNullOrEmpty
    $result.Baseline.Installer | Should -Match ([regex]::Escape($result.ParsedCode))
    $result.Baseline.Installer | Should -Not -Match ([regex]::Escape($result.OldCode))
    $result.OldHash | Should -BeExactly ('A' * 64)
    $result.CachedDownloads | Should -Be 0
    $result.Downloads | Should -Be 2
    $result.Known | Should -Be 2
    $result.Generic | Should -Be 0
    $result.Analyze | Should -Be 0
    $result.RejectedBorrowed | Should -BeTrue
    $result.LiveDestinations | Should -Be 0
    (Get-FileHash -LiteralPath $fixture).Hash | Should -BeExactly $hash
  }
}
