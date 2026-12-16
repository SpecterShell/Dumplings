#Requires -Version 7.6
# SPDX-License-Identifier: MIT
param([switch]$PlanOnly, [string]$BodyCapture)

BeforeDiscovery {
  $cases = @(Get-Content -LiteralPath "$PSScriptRoot/Fixtures.jsonl" | ForEach-Object {
      $fixture = ConvertFrom-Json -InputObject $_ -AsHashtable
      @{ Package = $fixture.Task; Fixture = $fixture; Plan = $PlanOnly.IsPresent; Capture = $BodyCapture }
    })
}

Describe 'Alternate GitHub Ice layouts' -Tag Offline {
  BeforeAll {
    $root = [IO.Path]::GetFullPath("$PSScriptRoot/../..")
    . "$PSScriptRoot/Contract.ps1"
    Import-Module PowerHTML, powershell-yaml -ErrorAction Stop
    Import-Module "$root/Core/Libraries/Logging.psm1" -Global
    . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package, Content.Html, Content.Format, Source.GitHubRelease

    function Invoke-AlternateGitHubIceReplay ($Name, $ScriptText, $ConfigText) {
      $dir = (New-Item -ItemType Directory -Path "$work/$Name").FullName
      [IO.File]::WriteAllText("$dir/Script.ps1", $ScriptText)
      [IO.File]::WriteAllText("$dir/Config.yaml", $ConfigText)
      @{ Version = '0.0.0'; Installer = @(); Locale = @() } | ConvertTo-Yaml -OutFile "$dir/State.yaml"
      $Global:DumplingsOutput = "$dir/Outputs"
      $ctx = New-DumplingsPackageTaskContext -Properties @{ Name = $Package; Path = $dir }
      $contexts.Add($ctx)
      & $ctx.ScriptPath -Context $ctx 6>$null
      $path = "$dir/Outputs/WinGet/$Package/$($Fixture.Version)"
      return @{ Context = $ctx; YAML = Read-WinGetLocalManifests -PackageIdentifier $Package -Path $path }
    }
  }

  It '<Package> preserves the whole dry manifest and only recovers notes for the pinned release' -ForEach $cases {
    $globals = 'DumplingsCache', 'DumplingsOutput', 'DumplingsPreference', 'DumplingsStorage'
    $saved = @{}
    foreach ($name in $globals) {
      $var = Get-Variable -Name $name -Scope Global -ErrorAction Ignore
      if ($var) { $saved[$name] = $var.Value }
    }
    $contexts = [Collections.Generic.List[object]]::new()
    try {
      $work = (New-Item -ItemType Directory -Path (Join-Path $TestDrive ([guid]::NewGuid()))).FullName
      $source = [IO.File]::ReadAllText("$root/Tasks/$Package/Script.ps1").ReplaceLineEndings("`n").TrimEnd()
      $config = [IO.File]::ReadAllText("$root/Tasks/$Package/Config.yaml").ReplaceLineEndings("`n")
      $oldTail = Get-AlternateGitHubIceTail $Fixture.UrlLocale
      $newTail = Get-AlternateGitHubIceTail $Fixture.UrlLocale -Migrated
      $legacyConfig = Get-GitHubIceLegacyConfig $Package $Fixture.Repository
      $iceConfig = Get-GitHubIceConfig $legacyConfig $Fixture.Repository 'zh-CN'
      if ($Plan) {
        $config | Should -BeExactly $legacyConfig
        $source.EndsWith($oldTail, [StringComparison]::Ordinal) | Should -BeTrue
        $before = $source
        $after = $source.Substring(0, $source.Length - $oldTail.Length) + $newTail
      } else {
        $config | Should -BeExactly $iceConfig
        $source.EndsWith($newTail, [StringComparison]::Ordinal) | Should -BeTrue
        $after = $source
        $before = $source.Substring(0, $source.Length - $newTail.Length) + $oldTail
      }
      Get-GitHubIceTextHash $before | Should -BeExactly $Fixture.BeforeSha256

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
      $references = @(foreach ($entry in $Fixture.ReferenceInstallers) {
          $index++
          $entry + @{ InstallerUrl = "https://example.invalid/old/$index.exe"; InstallerSha256 = 'A' * 64 }
        })
      ($identity + @{ ManifestType = 'installer'; Installers = $references }) |
        ConvertTo-Yaml -OutFile "$leaf/$Package.installer.yaml"
      foreach ($locale in $Fixture.ReferenceLocales) {
        ($identity + @{
          ManifestType    = ($locale -ceq $Fixture.ReferenceLocale ? 'defaultLocale' : 'locale')
          PackageLocale = $locale; Publisher = 'Offline publisher'; PackageName = 'Offline package'; License = 'MIT'
          ShortDescription = 'Offline fixture.'; ReleaseNotes = 'Must not carry forward.'
          ReleaseNotesUrl = 'https://example.invalid/old-notes'
        }) | ConvertTo-Yaml -OutFile "$leaf/$Package.locale.$locale.yaml"
      }

      $release = [pscustomobject]$Fixture.Release
      $release.published_at = [datetimeoffset]$release.published_at
      $release.assets = @($release.assets | ForEach-Object { [pscustomobject]$_ })
      $body = 'Publisher **notes** for this version.'
      if ($Capture) {
        # Preserve literal notes even if the whole body looks like a timestamp.
        $bodies = [System.Text.Json.JsonDocument]::Parse([IO.File]::ReadAllText($Capture))
        try { $body = $bodies.RootElement.GetProperty([string]$release.id).GetString() }
        finally { $bodies.Dispose() }
        Get-GitHubIceTextHash $body | Should -BeExactly $Fixture.BodySha256
        $body | Should -Not -BeNullOrEmpty
      }
      Add-Member -InputObject $release -NotePropertyName body -NotePropertyValue $body
      $probe = @{ Latest = $release; Retry = $null; Results = [Collections.Generic.List[object]]::new() }
      $discovery = "https://api.github.com/repos/$($Fixture.Repository)/releases/latest"
      $pinned = $release.url
      Mock Invoke-GitHubApi {
        $Uri.AbsoluteUri | Should -BeExactly $discovery
        return $probe.Latest
      }
      Mock Invoke-GitHubApi -ModuleName TaskIce {
        $Uri.AbsoluteUri | Should -BeExactly $pinned
        return $probe.Retry
      }
      Mock Invoke-GitHubApi -ModuleName WinGetSubmission { throw 'Unexpected submission HTTP' }
      Mock Invoke-GitHubApi -ModuleName WinGetGitHubRepo { throw 'Unexpected repository HTTP' }
      Mock Invoke-RestMethod -ModuleName Network.GitHub { throw 'Live HTTP is disabled' }
      Mock Get-WinGetGitHubApiTokenUser -ModuleName WinGetSubmission { @{ login = 'offline' } }
      Mock Register-PackageTaskInstallerSignature -ModuleName WinGetManifestUpdate {}
      Mock Get-WebResponseHeader -ModuleName WinGetManifestUpdate { throw 'Unexpected installer network request' }
      Mock Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate {
        $Uri.AbsoluteUri | Should -BeIn $Fixture.Installers.InstallerUrl
        [IO.File]::WriteAllText($DestinationPath, $Uri.AbsoluteUri)
        @{ DestinationPath = $DestinationPath; FinalUri = $Uri.AbsoluteUri; HttpStatusCode = 200; ResponseHeaders = '' }
      }
      $savedLegacyProvider = Get-DumplingsTaskDeliveryProvider -Kind 'Legacy'
      $wrappedLegacyProvider = @{}
      if ($savedLegacyProvider) { foreach ($k in $savedLegacyProvider.Keys) { $wrappedLegacyProvider[$k] = $savedLegacyProvider[$k] } }
      $wrappedLegacyProvider['SubmitIceMetadata'] = {
        param ($Ctx, $Itm, $Vals)
        $outcome = WinGetSubmission\Submit-DumplingsIceMetadata -Context $Ctx -Item $Itm -Values $Vals
        $probe.Results.Add(@{ Target = $Itm.Target; Value = $Vals.ReleaseNotes; Outcome = $outcome })
        return $outcome
      }.GetNewClosure()
      Register-DumplingsTaskDeliveryProvider -Kind 'Legacy' -Handlers $wrappedLegacyProvider

      $old = Invoke-AlternateGitHubIceReplay -Name Before -ScriptText $before -ConfigText $legacyConfig
      $new = Invoke-AlternateGitHubIceReplay -Name After -ScriptText $after -ConfigText $iceConfig
      $old.YAML.Installer | Should -Not -BeNullOrEmpty
      Test-ObjectValueEqual $old.YAML $new.YAML | Should -BeTrue
      foreach ($result in $old, $new) {
        Test-ObjectValueEqual @(ConvertTo-AlternateGitHubIceInstallerFixture $result.Context.CurrentState.Installer) $Fixture.Installers | Should -BeTrue
        ($result.Context.CurrentState.Locale.Key -join ',') | Should -BeExactly ($Fixture.UrlLocale -ceq 'zh-CN' ? 'ReleaseNotesUrl,ReleaseNotes' : 'ReleaseNotes,ReleaseNotesUrl')
      }
      $effective = $new.YAML | ConvertFrom-WinGetManifestYaml
      Compare-Object @($Fixture.Installers.InstallerUrl | Sort-Object -Unique) @($effective.Installers.InstallerUrl | Sort-Object -Unique) -CaseSensitive |
        Should -BeNullOrEmpty
      (ConvertFrom-Yaml -Yaml $new.YAML.Locale['zh-CN']).ReleaseNotes | Should -Not -BeNullOrEmpty
      (ConvertFrom-Yaml -Yaml $new.YAML.Locale[$Fixture.UrlLocale]).ReleaseNotesUrl | Should -BeExactly $release.html_url
      $new.Context.IceSnapshot.MissingFields | Should -BeNullOrEmpty

      $release.body = '  '
      $oldMissing = Invoke-AlternateGitHubIceReplay -Name BeforeMissing -ScriptText $before -ConfigText $legacyConfig
      $newMissing = Invoke-AlternateGitHubIceReplay -Name AfterMissing -ScriptText $after -ConfigText $iceConfig
      Test-ObjectValueEqual $oldMissing.YAML $newMissing.YAML | Should -BeTrue
      $newMissing.YAML.Locale.Values | ForEach-Object { (ConvertFrom-Yaml -Yaml $_).ReleaseNotes | Should -BeNullOrEmpty }
      $newMissing.YAML.Installer | Should -BeExactly $new.YAML.Installer
      $task = $newMissing.Context
      $task.IceSnapshot.MissingFields | Should -Be @('ReleaseNotes')

      # Persist only in the disposable task directory, with submission disabled.
      $Global:DumplingsPreference.Dry = $false
      $Global:DumplingsPreference.EnableSubmit = $false
      try { Write-DumplingsTaskSnapshot -Context $task -CurrentState $task.CurrentState }
      finally {
        $Global:DumplingsPreference.Dry = $true
        $Global:DumplingsPreference.EnableSubmit = $true
      }
      $stateFiles = @(Get-ChildItem -LiteralPath "$work/AfterMissing" -File -Filter '*.yaml')
      $hashes = @($stateFiles | Get-FileHash)
      $task = New-DumplingsPackageTaskContext -Properties @{ Name = $Package; Path = "$work/AfterMissing" }
      $contexts.Add($task)
      $item = (Get-DumplingsTaskData -Context $task).PendingMetadata[0]
      $item.Lookup.Tag | Should -BeExactly $release.tag_name
      $item.Lookup.ReleaseId | Should -BeExactly ([string]$release.id)
      Should -Invoke Invoke-GitHubApi -ModuleName TaskIce -Times 0 -Exactly

      $probe.Retry = [pscustomobject]@{ id = $release.id; url = $pinned; tag_name = "$($release.tag_name).1"; body = 'Wrong version.' }
      Invoke-DumplingsTaskIce -Context $task -RunId wrongTag
      $probe.Results.Count | Should -Be 0
      $probe.Retry.tag_name = $release.tag_name
      $probe.Retry.id++
      Invoke-DumplingsTaskIce -Context $task -RunId wrongId
      $probe.Results.Count | Should -Be 0
      $probe.Retry.id = $release.id
      $probe.Retry.body = 'Late **notes** for the pinned release.'
      Invoke-DumplingsTaskIce -Context $task -RunId late
      $probe.Results.Count | Should -Be 1
      $probe.Results[0].Outcome | Should -BeExactly 'DryRun'
      $probe.Results[0].Target.PackageIdentifier | Should -BeExactly $Package
      $probe.Results[0].Target.PackageVersion | Should -BeExactly $Fixture.Version
      $probe.Results[0].Target.PackageLocale | Should -BeExactly 'zh-CN'
      $probe.Results[0].Value | Should -BeExactly 'Late notes for the pinned release.'
      Compare-Object $hashes @(Get-ChildItem -LiteralPath "$work/AfterMissing" -File -Filter '*.yaml' | Get-FileHash) -Property Path, Hash |
        Should -BeNullOrEmpty
      Should -Invoke Invoke-GitHubApi -Times 4 -Exactly
      Should -Invoke Invoke-GitHubApi -ModuleName TaskIce -Times 3 -Exactly
      Should -Invoke Invoke-GitHubApi -ModuleName WinGetSubmission -Times 0 -Exactly
      Should -Invoke Invoke-GitHubApi -ModuleName WinGetGitHubRepo -Times 0 -Exactly
    } finally {
      if ($savedLegacyProvider) { Register-DumplingsTaskDeliveryProvider -Kind 'Legacy' -Handlers $savedLegacyProvider }
      foreach ($ctx in $contexts) { $ctx.ArtifactOwner.Dispose() }
      foreach ($name in $globals) {
        if ($saved.ContainsKey($name)) { Set-Variable -Name $name -Scope Global -Value $saved[$name] }
        else { Remove-Variable -Name $name -Scope Global -ErrorAction Ignore }
      }
    }
  }
}
