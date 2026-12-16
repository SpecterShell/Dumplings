#Requires -Version 7.6
# SPDX-License-Identifier: MIT
param([string]$PluginStage)

Describe 'ADInstruments exact-release metadata' -Tag Offline {
  BeforeAll {
    $root = [IO.Path]::GetFullPath("$PSScriptRoot/../../..")
    Import-Module powershell-yaml, PowerHTML -ErrorAction Stop
    Import-Module "$root/Core/Libraries/Logging.psm1" -Global
    Import-Module "$root/Core/Libraries/Execution.psm1" -Global
    if ($PluginStage) {
      $null = & "$PluginStage/Import-Plugins.ps1"
      (Get-Command Register-DumplingsTaskIce).Module.Path | Should -BeExactly (Join-Path $PluginStage 'Plugins/Task.Commands/Libraries/Tasks/TaskIce.psm1')
      Get-Module PackageModule, InstallerParsers | Should -BeNullOrEmpty
    } else {
      . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package
    }
    $globals = @{}
    foreach ($name in 'DumplingsStorage', 'DumplingsSessionStorage', 'DumplingsPreference', 'DumplingsOutput', 'DumplingsCache') {
      $v = Get-Variable -Name $name -Scope Global -ErrorAction Ignore
      if ($v) { $globals[$name] = $v.Value }
    }
    $template = (Get-Content "$root/Conformance/task-state/explicit-state.v1.json" -Raw | ConvertFrom-Json -AsHashtable).referenceManifest
    $provider = New-Item -ItemType Directory -Path "$TestDrive/#ADInstruments"
    Copy-Item -LiteralPath "$root/Tasks/#ADInstruments/Ice.ps1" -Destination $provider
  }
  AfterAll {
    foreach ($name in 'DumplingsStorage', 'DumplingsSessionStorage', 'DumplingsPreference', 'DumplingsOutput', 'DumplingsCache') {
      if ($globals.ContainsKey($name)) { Set-Variable -Name $name -Scope Global -Value $globals[$name] }
      else { Remove-Variable -Scope Global -Name $name -ErrorAction Ignore }
    }
  }
  It 'dry-submits <Task> and fills only the exact catalog version' -ForEach @(Import-Csv "$PSScriptRoot/Catalog.csv" | ForEach-Object { @{ Task = $_.Task; Id = $_.Id; Page = $_.Page; Field = $_.Field } }) {
    $ErrorActionPreference = 'Stop'
    $dir = (New-Item -ItemType Directory -Path "$TestDrive/$Task").FullName
    Copy-Item -LiteralPath "$root/Tasks/$Task/Config.yaml", "$root/Tasks/$Task/Script.ps1" -Destination $dir
    @{ StateFormat = 2; State = @{ Version = '2.0'; RealVersion = '2.0.0400'; Locale = @(); Installer = @() } } | ConvertTo-Yaml -OutFile "$dir/Log_1.yaml"
    $stateHash = (Get-FileHash "$dir/Log_1.yaml").Hash
    $global:DumplingsPreference = @{ EnableWrite = $true; EnableSubmit = $true; EnableMessage = $false; Force = $true; Dry = $true; LocalRepoPath = "$dir/repo"; SkipInstallerAnalysis = $true; WinGetOriginRepoOwner = 'offline' }
    $global:DumplingsOutput = "$dir/output"
    $global:DumplingsCache = (New-Item -ItemType Directory -Path "$dir/cache").FullName
    $catalog = @(@{ ID = $Id; DownloadURL = "Installers/win/$Page.msi"; Version = '2.1'; ChartVersion = 9; 'Release Date' = '2026-01-03' })
    $asset = $Id -eq 'TrignoWirelessSystem' ? 'Trigno Wireless_2.1' : $Page
    $assetUrl = "https://cdn.adinstruments.com/Installers/win/$asset.msi"
    $global:DumplingsStorage = [hashtable]::Synchronized(@{ __DumplingsWinGetSubmissionClaims = [Collections.Concurrent.ConcurrentDictionary[string, string]]::new() })
    $global:DumplingsSessionStorage = @{ TaskExports = [ordered]@{}; TaskDependencyExports = @{ '#ADInstruments' = @{ ADInstrumentsApps = $catalog; ADInstrumentsApps8 = $catalog } } }
    $manifest = Copy-Object $template
    $manifest.PackageIdentifier = $Task
    $manifest.PackageVersion = '2.0.0400'
    $manifest.InstallerType = 'msi'
    $leaf = Get-WinGetLocalPackagePath -PackageIdentifier $Task -PackageVersion $manifest.PackageVersion -RootPath "$dir/repo/manifests"
    $null = New-Item -ItemType Directory -Path $leaf -Force
    $manifest | ConvertTo-Yaml -OutFile "$leaf/$Task.yaml"
    $pub = & "$PSScriptRoot/../New-OfflineLocalPublication.ps1" -RepoPath "$dir/repo"
    $old = @{ SourceVersion = '2.0'; PackageVersion = '2.0.0400'; PackageIdentifier = $Task; PackageLocale = 'en-US'; PublicationBindings = @(Get-WinGetPublicationIceBinding -Publication $pub) }
    @{ PendingMetadata = @(@{ SnapshotId = 1; Target = $old; Lookup = @{ Page = $Page }; PendingFields = @($Field); RemainingRuns = 2; Values = @{} }) } | ConvertTo-Yaml -OutFile "$dir/Data.yaml"
    $dataHash = (Get-FileHash "$dir/Data.yaml").Hash
    $versions = [Collections.Generic.Queue[string]]::new([string[]]@('2.0', '2.1'))
    $deliveries = [Collections.Generic.List[object]]::new()

    Mock Get-TempFile {
      $path = Join-Path $dir 'cache/product.msi'
      [IO.File]::WriteAllText($path, 'offline bytes')
      $path
    }
    Mock Read-ProductVersionFromMsi { '2.1.0400' }
    Mock Register-PackageTaskInstallerSignature -ModuleName WinGetManifestUpdate {}
    Mock Get-WebResponseHeader -ModuleName WinGetManifestUpdate { throw 'Unexpected header request' }
    Mock Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate { throw 'Expected the cached MSI' }
    Mock Invoke-GitHubApi -ModuleName WinGetGitHubRepo { throw 'Unexpected repository request' }
    Mock Submit-DumplingsPublicationIceMetadata -ModuleName WinGetPublicationIce {
      $deliveries.Add(@{ Target = $Item.Target; Value = $Values[$Field] })
      'DryRun'
    }
    Mock Invoke-WebRequest -ModuleName TaskIce {
      if ($Uri -ne "https://www.adinstruments.com/support/downloads/windows/$Page") { throw "Unexpected metadata request: $Uri" }
      $titleAttribute = $Id -eq 'EquivitalLifeMonitor' ? 'id="pagetitle"' : 'class="page-title"'
      $v = $versions.Dequeue()
      "<h1 $titleAttribute>$Id $v</h1><div><div class='field__label'>Release Notes</div><p>Fixed $Page $v.</p></div><a href='/manuals/$Page-$v.pdf'>Release Notes</a>"
    }
    $ctx = New-DumplingsPackageTaskContext -Properties @{ Name = $Task; Path = $dir; Services = @{ publish = @($pub) } }
    try {
      Invoke-DumplingsTaskIce -Context $ctx -RunId 'deferred-dry'
      $deliveries.Count | Should -Be 1
      $deliveries[0].Target.PackageVersion | Should -BeExactly '2.0.0400'
      $deliveries[0].Value | Should -BeExactly ($Field -eq 'ReleaseNotes' ? "Fixed $Page 2.0." : "https://www.adinstruments.com/manuals/$Page-2.0.pdf")
      & $ctx.ScriptPath -Context $ctx
      $ctx.IceSnapshot.MissingFields | Should -BeNullOrEmpty
      $ctx.IceSnapshot.Target.PackageVersion | Should -BeExactly '2.1.0400'
      $ctx.IceSnapshot.Target.SourceVersion | Should -BeExactly '2.1'
      $bundle = Read-WinGetLocalManifests -PackageIdentifier $Task -Path "$dir/output/WinGet/$Task/offline-pub" | ConvertFrom-WinGetManifestYaml
      $bundle.DefaultLocalization[$Field] | Should -BeExactly ($Field -eq 'ReleaseNotes' ? "Fixed $Page 2.1." : "https://www.adinstruments.com/manuals/$Page-2.1.pdf")
      [uri]::UnescapeDataString($bundle.Installers[0].InstallerUrl) | Should -BeExactly $assetUrl
      $target = $ctx.IceSnapshot.Target
      $other = & "$provider/Ice.ps1" -Target $target -Lookup $ctx.IceSnapshot.Lookup -Fields $Field -Response "<h1 class='page-title'>$Id 2.10</h1><div><div class='field__label'>Release Notes</div><p>Wrong release</p></div><a href='/wrong.pdf'>Release Notes</a>"
      $other.Count | Should -Be 0
      (Get-FileHash "$dir/Log_1.yaml").Hash | Should -BeExactly $stateHash
      (Get-FileHash "$dir/Data.yaml").Hash | Should -BeExactly $dataHash
    } finally { $ctx.ArtifactOwner.Dispose() }
  }
}
