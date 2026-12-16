#Requires -Version 7.6
# SPDX-License-Identifier: MIT
param([switch]$PlanOnly, [string[]]$Task)

BeforeDiscovery {
  $cases = @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter 'Fixtures*.jsonl' -File | Sort-Object Name | Get-Content | ForEach-Object {
      $case = ConvertFrom-Json -InputObject $_ -AsHashtable
      if (!$Task -or $case.Task -in $Task) { @{ Package = $case.Task; Fixture = $case; ProbePlan = $PlanOnly.IsPresent } }
    })
}

Describe 'GitHub Ice parity' -Tag Offline {
  BeforeAll {
    $root = [IO.Path]::GetFullPath("$PSScriptRoot/../..")
    . "$PSScriptRoot/Contract.ps1"
    Import-Module PowerHTML, powershell-yaml -ErrorAction Stop
    Import-Module "$root/Core/Libraries/Logging.psm1" -Global
    . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package, Content.Html, Content.Format, Source.GitHubRelease

    function Get-ReplayTask ([string]$Mode) {
      $dir = (New-Item -ItemType Directory -Path "$work/$Mode").FullName
      [IO.File]::WriteAllText("$dir/Script.ps1", ($Mode -eq 'Before' ? $before : $after))
      [IO.File]::WriteAllText("$dir/Config.yaml", ($Mode -eq 'Before' ? $legacyConfig : $iceConfig))
      @{ StateFormat = 2; State = @{ Version = '0.0.0'; Installer = @(); Locale = @() } } | ConvertTo-Yaml -OutFile "$dir/Log_1.yaml"
      $Global:DumplingsOutput = "$dir/Outputs"
      $pub = & "$root/Conformance/task-migrations/New-OfflineLocalPublication.ps1" -RepoPath "$work/repo"
      $task = New-DumplingsPackageTaskContext -Properties @{ Name = $Package; Path = $dir; Services = @{ publish = @($pub) } }
      $contexts.Add($task)
      if ($Fixture.DeclaredSource) {
        $binding = Resolve-DumplingsTaskSource -Registry $registry -TaskName $Package -Source $task.Config.Source
        $binding.ScriptPath | Should -BeExactly (Join-Path $provider 'Libraries/Read-GitHubRelease.ps1')
        $binding.Services['github-api'] | Should -BeExactly $providerClient
        $binding.Services['github-api'] = $mockClient
        $scope = [Dumplings.Core.ResourceScope]::new($Package)
        try {
          $Global:DumplingsSessionStorage = @{ SourceBinding = $binding; TaskScope = $scope }
          & $task.ScriptPath -Context $task 6>$null
        } finally { $scope.Dispose() }
      } else { & $task.ScriptPath -Context $task 6>$null }
      return $task
    }

    function Get-FrozenInstallers ($Entries) {
      @($Entries | ForEach-Object {
          $entry = $_
          $row = [ordered]@{}
          foreach ($key in 'Architecture', 'InstallerType', 'InstallerLocale', 'Scope', 'NestedInstallerType', 'InstallerUrl') {
            if ($entry[$key]) { $row[$key] = $entry[$key] }
          }
          $row
        })
    }
  }

  It '<Package> preserves complete dry manifests and isolates missing, wrong and late notes' -ForEach $cases {
    $names = 'DumplingsCache', 'DumplingsOutput', 'DumplingsPreference', 'DumplingsStorage', 'DumplingsSessionStorage', 'GitHubIceProviderReplay'
    $saved = @{}
    foreach ($name in $names) {
      $var = Get-Variable -Name $name -Scope Global -ErrorAction Ignore
      if ($var) { $saved[$name] = $var.Value }
    }
    $contexts = [Collections.Generic.List[object]]::new()
    try {
      $work = (New-Item -ItemType Directory -Path (Join-Path $TestDrive ([guid]::NewGuid()))).FullName
      $source = [IO.File]::ReadAllText("$root/Tasks/$Package/Script.ps1").ReplaceLineEndings("`n").TrimEnd()
      $oldTail = Get-GitHubIceTail $Fixture.Locale $Fixture.DefaultUrlLocale -DeclaredSource:$Fixture.DeclaredSource -LeadingNotesComment:([bool]$Fixture.LeadingNotesComment)
      $newTail = Get-GitHubIceTail $Fixture.Locale $Fixture.DefaultUrlLocale -DeclaredSource:$Fixture.DeclaredSource -Migrated
      $legacyConfig = Get-GitHubIceLegacyConfig $Package $Fixture.Repository -DeclaredSource:$Fixture.DeclaredSource -Skip:([bool]$Fixture.Skip)
      $iceConfig = Get-GitHubIceConfig $legacyConfig $Fixture.Repository $Fixture.Locale $Fixture.TagPrefix
      $isCustomNotes = [bool]$Fixture.CustomNotes
      $isIceRetired = [bool]$Fixture.IceRetired
      if ($isIceRetired) {
        $after = $source
        $before = $source
        $rawCfg = [IO.File]::ReadAllText("$root/Tasks/$Package/Config.yaml").ReplaceLineEndings("`n")
        ($rawCfg -replace '(?m)^StateFormat:\s*2\n', '') | Should -BeExactly $legacyConfig
        $iceConfig = $legacyConfig
      } elseif ($isCustomNotes) {
        $after = $source
        $before = $source
        ([IO.File]::ReadAllText("$root/Tasks/$Package/Config.yaml").ReplaceLineEndings("`n") -replace '(?m)^StateFormat:\s*2\n', '') | Should -BeExactly ($iceConfig -replace '(?m)^StateFormat:\s*2\n', '')
      } elseif ($ProbePlan) {
        $source.EndsWith($oldTail, [StringComparison]::Ordinal) | Should -BeTrue
        $before = $source
        $after = $source.Substring(0, $source.Length - $oldTail.Length) + $newTail
        Get-GitHubIceTextHash $before | Should -BeExactly $Fixture.BeforeSha256
      } else {
        $source.EndsWith($newTail, [StringComparison]::Ordinal) | Should -BeTrue
        $after = $source
        $before = $source.Substring(0, $source.Length - $newTail.Length) + $oldTail
        ([IO.File]::ReadAllText("$root/Tasks/$Package/Config.yaml").ReplaceLineEndings("`n") -replace '(?m)^StateFormat:\s*2\n', '') | Should -BeExactly ($iceConfig -replace '(?m)^StateFormat:\s*2\n', '')
        Get-GitHubIceTextHash $before | Should -BeExactly $Fixture.BeforeSha256
      }

      $Global:DumplingsCache = (New-Item -ItemType Directory "$work/cache").FullName
      $Global:DumplingsStorage = [hashtable]::Synchronized(@{
          __DumplingsWinGetSubmissionClaims = [Collections.Concurrent.ConcurrentDictionary[string, string]]::new([StringComparer]::OrdinalIgnoreCase)
        })
      $Global:DumplingsPreference = @{
        Force = $true; Dry = $true; EnableSubmit = $true; EnableWrite = $true; EnableMessage = $false
        SkipInstallerAnalysis = $true; LocalRepoPath = "$work/repo"; WinGetOriginRepoOwner = 'offline'
      }
      $leaf = Get-WinGetLocalPackagePath -PackageIdentifier $Package -PackageVersion '0.0.0' -RootPath "$work/repo/manifests"
      $null = New-Item -ItemType Directory -Path $leaf -Force
      $identity = [ordered]@{ PackageIdentifier = $Package; PackageVersion = '0.0.0'; ManifestVersion = '1.28.0' }
      ($identity + @{ ManifestType = 'version'; DefaultLocale = $Fixture.ReferenceLocale }) |
        ConvertTo-Yaml -OutFile "$leaf/$Package.yaml"
      $index = 0
      $referenceInstallers = @(foreach ($entry in $Fixture.ReferenceInstallers) {
          $index++
          $entry + @{ InstallerUrl = "https://example.invalid/old/$index.exe"; InstallerSha256 = 'A' * 64 }
        })
      ($identity + @{ ManifestType = 'installer'; Installers = $referenceInstallers }) | ConvertTo-Yaml -OutFile "$leaf/$Package.installer.yaml"
      foreach ($locale in @($Fixture.ReferenceLocale, $Fixture.Locale) | Select-Object -Unique) {
        $doc = $identity + @{
          ManifestType    = ($locale -ceq $Fixture.ReferenceLocale ? 'defaultLocale' : 'locale')
          PackageLocale = $locale; Publisher = 'Offline publisher'; PackageName = 'Offline package'; License = 'MIT'
          ShortDescription = 'Offline fixture.'; ReleaseNotes = 'Must not carry forward.'
          ReleaseNotesUrl = 'https://example.invalid/old-notes'
        }
        $doc | ConvertTo-Yaml -OutFile "$leaf/$Package.locale.$locale.yaml"
      }

      $version = Get-GitHubIceSourceVersion $Fixture.Tag $Fixture.TagPrefix
      $discoveryRepo = $Fixture.DiscoveryRepository ?? $Fixture.Repository
      $discoveryReleases = "https://api.github.com/repos/$discoveryRepo/releases"
      $releases = "https://api.github.com/repos/$($Fixture.Repository)/releases"
      $html = "https://github.com/$($Fixture.Repository)/releases/tag/$($Fixture.Tag)"
      $assets = @([pscustomobject]@{ name = 'fixture-decoy-checksums.txt'; browser_download_url = 'https://example.invalid/decoy' })
      $assets += @($Fixture.Installers | ForEach-Object {
          [pscustomobject]@{ name = [Uri]::UnescapeDataString($_.InstallerUrl.Split('/')[-1]); browser_download_url = $_.InstallerUrl }
        })
      $frozen = [pscustomobject]@{
        id = 713001; url = "$releases/713001"; tag_name = $Fixture.Tag; html_url = $html; draft = $false
        published_at = [datetimeoffset]'2026-01-04T01:23:00+02:00'
        body = ($Fixture.Body ?? 'Publisher **notes** for this version.'); assets = $assets
      }
      $probe = @{ Latest = $frozen; Retry = $null; Results = [Collections.Generic.List[object]]::new() }
      if ($Fixture.DeclaredSource) {
        Import-Module "$root/Core/Libraries/Framework.psm1" -Global -ErrorAction Stop
    Import-Module "$root/Modules/Dumplings.Plugins/Plugins/Source.Core/Libraries/Source/SourceProvider.psm1" -Global -ErrorAction Stop
        Import-Module "$root/Core/Libraries/PluginRuntime.psm1" -Global -ErrorAction Stop
        $provider = (Resolve-Path -LiteralPath "$root/Modules/Dumplings.Plugins/Plugins/Source.GitHubRelease").ProviderPath
        $providerClient = (Resolve-Path -LiteralPath "$provider/../Network.GitHub/Network.GitHub.psm1").ProviderPath
        $registry = [Dumplings.Core.ProviderRegistry]::new()
        $null = Invoke-DumplingsPluginHook -Runtime $Global:DumplingsTestPluginRuntime -Name 'providers:register' -Context @{ Registry = $registry }
        $registry.Seal()
        $mockClient = Join-Path $work 'OfflineGitHubClient.psm1'
        [IO.File]::WriteAllText($mockClient, @'
function Invoke-GitHubApi {
  [CmdletBinding()]
  param([uri]$Uri)
  $fixture = $Global:GitHubIceProviderReplay
  if ($Uri.AbsoluteUri -cne $fixture.Endpoint -or $fixture.Reader -notin (Get-PSCallStack).ScriptName) {
    throw 'Unexpected discovery transport or caller in the GitHub source replay.'
  }
  $fixture.Calls++
  return $fixture.Probe.Latest
}
Export-ModuleMember -Function Invoke-GitHubApi
'@)
        $Global:GitHubIceProviderReplay = @{
          Endpoint = "$releases/latest"; Reader = [IO.Path]::GetFullPath((Join-Path $provider 'Libraries/Read-GitHubRelease.ps1')); Probe = $probe; Calls = 0
        }
      }
      Mock Invoke-GitHubApi {
        if ($Fixture.DeclaredSource) { throw 'The declared source task bypassed its bound client.' }
        $Uri.AbsoluteUri | Should -BeExactly "$discoveryReleases/latest"
        return $probe.Latest
      }
      Mock Invoke-GitHubApi -ModuleName TaskIce {
        $Uri.AbsoluteUri | Should -BeExactly "$releases/713001"
        return $probe.Retry
      }
      Mock Invoke-GitHubApi -ModuleName WinGetGitHubRepo { throw 'Unexpected repository HTTP' }
      Mock Invoke-RestMethod -ModuleName Network.GitHub { throw 'Live HTTP is disabled' }
      Mock Register-PackageTaskInstallerSignature -ModuleName WinGetManifestUpdate {}
      Mock Get-WebResponseHeader -ModuleName WinGetManifestUpdate { throw 'Unexpected installer network request' }
      Mock Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate {
        $Uri.AbsoluteUri | Should -BeIn $Fixture.Installers.InstallerUrl
        [IO.File]::WriteAllText($DestinationPath, $Uri.AbsoluteUri)
        @{ DestinationPath = $DestinationPath; FinalUri = $Uri.AbsoluteUri; HttpStatusCode = 200; ResponseHeaders = '' }
      }
      $savedPubProvider = Get-DumplingsTaskDeliveryProvider -Kind 'Publication'
      $wrappedPubProvider = @{}
      if ($savedPubProvider) { foreach ($k in $savedPubProvider.Keys) { $wrappedPubProvider[$k] = $savedPubProvider[$k] } }
      $wrappedPubProvider['SubmitIceMetadata'] = {
        param ($Ctx, $Itm, $Vals)
        $outcome = WinGetPublicationIce\Submit-DumplingsPublicationIceMetadata -Context $Ctx -Item $Itm -Values $Vals
        $probe.Results.Add(@{ Target = $Itm.Target; Value = $Vals.ReleaseNotes; Outcome = $outcome })
        return $outcome
      }.GetNewClosure()
      Register-DumplingsTaskDeliveryProvider -Kind 'Publication' -Handlers $wrappedPubProvider

      $tasks = if ($isIceRetired -or $isCustomNotes) { @((Get-ReplayTask After)) } else { @((Get-ReplayTask Before), (Get-ReplayTask After)) }
      foreach ($task in $tasks) {
        Test-ObjectValueEqual @(Get-FrozenInstallers $task.CurrentState.Installer) $Fixture.Installers | Should -BeTrue
      }
      $afterYaml = Read-WinGetLocalManifests -PackageIdentifier $Package -Path "$work/After/Outputs/WinGet/$Package/offline-pub"
      if (-not ($isIceRetired -or $isCustomNotes)) {
        $beforeYaml = Read-WinGetLocalManifests -PackageIdentifier $Package -Path "$work/Before/Outputs/WinGet/$Package/offline-pub"
        Test-ObjectValueEqual $beforeYaml $afterYaml | Should -BeTrue
      }
      $effective = $afterYaml | ConvertFrom-WinGetManifestYaml
      Compare-Object @($Fixture.Installers.InstallerUrl | Sort-Object -Unique) @($effective.Installers.InstallerUrl | Sort-Object -Unique) -CaseSensitive |
        Should -BeNullOrEmpty
      $notes = ConvertFrom-Yaml -Yaml $afterYaml.Locale[$Fixture.Locale] -Ordered
      $notes.ReleaseNotes | Should -BeExactly 'Publisher notes for this version.'
      $urlLocale = $Fixture.DefaultUrlLocale ? $Fixture.ReferenceLocale : $Fixture.Locale
      (ConvertFrom-Yaml -Yaml $afterYaml.Locale[$urlLocale]).ReleaseNotesUrl | Should -BeExactly $html
      if ($isIceRetired) {
        $tasks[0].IceSnapshot | Should -BeNullOrEmpty
        return
      }
      $tasks[-1].IceSnapshot.MissingFields | Should -BeNullOrEmpty

      $frozen.body = $null
      $task = Get-ReplayTask Missing
      $dryYaml = Read-WinGetLocalManifests -PackageIdentifier $Package -Path "$work/Missing/Outputs/WinGet/$Package/offline-pub"
      $dryYaml.Locale.Values | ForEach-Object { (ConvertFrom-Yaml -Yaml $_).ReleaseNotes | Should -BeNullOrEmpty }
      $dryYaml.Installer | Should -BeExactly $afterYaml.Installer
      $task.IceSnapshot.MissingFields | Should -Be @('ReleaseNotes')
      $task.IceSnapshot.Lookup.Tag | Should -BeExactly $Fixture.Tag
      $task.IceSnapshot.Lookup.ReleaseId | Should -BeExactly '713001'
      Should -Invoke Invoke-GitHubApi -ModuleName TaskIce -Times 0 -Exactly

      $item = [ordered]@{
        SnapshotId = 1; Target = $task.IceSnapshot.Target; Lookup = $task.IceSnapshot.Lookup
        PendingFields = @('ReleaseNotes'); RemainingRuns = 3; Values = @{}
      }
      if ($Fixture.DeclaredSource) {
        # Seed the disposable snapshot without authorizing any submission.
        $Global:DumplingsPreference.Dry = $false
        $Global:DumplingsPreference.EnableSubmit = $false
        try { Write-DumplingsTaskSnapshot -Context $task -CurrentState $task.CurrentState }
        finally {
          $Global:DumplingsPreference.EnableSubmit = $true
          $Global:DumplingsPreference.Dry = $true
        }
        $stateBefore = @(Get-ChildItem -LiteralPath "$work/Missing" -File -Filter '*.yaml' | Get-FileHash)
        $pub = & "$root/Conformance/task-migrations/New-OfflineLocalPublication.ps1" -RepoPath "$work/repo"
        $task = New-DumplingsPackageTaskContext -Properties @{ Name = $Package; Path = "$work/Missing"; Services = @{ publish = @($pub) } }
        $contexts.Add($task)
        $item = (Get-DumplingsTaskData -Context $task).PendingMetadata[0]
        $item.Lookup.Tag | Should -BeExactly $Fixture.Tag
        $item.Lookup.ReleaseId | Should -BeExactly '713001'
      } else { $task.TaskData = @{ PendingMetadata = @($item) } }
      $probe.Retry = [pscustomobject]@{ id = 713001; url = "$releases/713001"; tag_name = "$($Fixture.Tag).1"; body = 'Wrong version.' }
      Invoke-DumplingsTaskIce -Context $task -RunId wrong
      $probe.Results.Count | Should -Be 0
      $probe.Retry.tag_name = $Fixture.Tag
      if ($Fixture.TagPrefix) {
        $probe.Retry.id = 713002
        Invoke-DumplingsTaskIce -Context $task -RunId wrongId
        $probe.Results.Count | Should -Be 0
        $probe.Retry.id = 713001
      }
      $probe.Retry.body = 'Late **notes** for the pinned release.'
      Invoke-DumplingsTaskIce -Context $task -RunId late
      $probe.Results.Count | Should -Be 1
      $probe.Results[0].Outcome | Should -BeExactly 'DryRun'
      $probe.Results[0].Target.PackageVersion | Should -BeExactly $version
      $probe.Results[0].Value | Should -BeExactly 'Late notes for the pinned release.'
      $item.RemainingRuns | Should -Be 3
      $item.Values.Count | Should -Be 0
      Should -Invoke Invoke-GitHubApi -ModuleName TaskIce -Times ($Fixture.TagPrefix ? 3 : 2) -Exactly
      Should -Invoke Invoke-GitHubApi -ModuleName WinGetGitHubRepo -Times 0 -Exactly
      if ($Fixture.DeclaredSource) {
        $Global:GitHubIceProviderReplay.Calls | Should -Be 3
        $stateAfter = @(Get-ChildItem -LiteralPath "$work/Missing" -File -Filter '*.yaml' | Get-FileHash)
        Compare-Object $stateBefore $stateAfter -Property Path, Hash | Should -BeNullOrEmpty
      } else {
        Get-ChildItem -LiteralPath "$work/Missing" -Filter 'Data.yaml' | Should -BeNullOrEmpty
      }
    } finally {
      if ($savedPubProvider) { Register-DumplingsTaskDeliveryProvider -Kind 'Publication' -Handlers $savedPubProvider }
      foreach ($task in $contexts) { $task.ArtifactOwner.Dispose() }
      foreach ($name in $names) {
        if ($saved.ContainsKey($name)) { Set-Variable -Name $name -Scope Global -Value $saved[$name] }
        else { Remove-Variable -Name $name -Scope Global -ErrorAction Ignore }
      }
    }
  }
}
