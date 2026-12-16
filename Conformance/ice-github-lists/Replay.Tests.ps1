#Requires -Version 7.6
# SPDX-License-Identifier: MIT
param([switch]$PlanOnly, [string]$SourceDirectory)

BeforeDiscovery {
  $cases = @(Get-Content -LiteralPath "$PSScriptRoot/Fixtures.jsonl" | ForEach-Object {
      $row = ConvertFrom-Json -InputObject $_ -AsHashtable
      @{ Package = $row.Task; Fixture = $row; Plan = $PlanOnly.IsPresent; Capture = $SourceDirectory }
    })
}

Describe 'GitHub list and filtered notes parity' -Tag Offline {
  BeforeAll {
    $root = [IO.Path]::GetFullPath("$PSScriptRoot/../..")
    . "$PSScriptRoot/Contract.ps1"
    Import-Module PowerHTML, powershell-yaml -ErrorAction Stop
    Import-Module "$root/Core/Libraries/Logging.psm1" -Global
    . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package, Content.Html, Content.Format, Source.GitHubRelease

    function Invoke-ReleaseListIceReplay ($Name, $ScriptText, $ConfigText, [switch]$Ice) {
      $dir = (New-Item -ItemType Directory "$work/$Name").FullName
      [IO.File]::WriteAllText("$dir/Script.ps1", $ScriptText)
      [IO.File]::WriteAllText("$dir/Config.yaml", $ConfigText)
      if ($Fixture.Custom -and $Ice) { Copy-Item -LiteralPath "$root/Tasks/$Package/Ice.ps1" -Destination "$dir/Ice.ps1" }
      @{ StateFormat = 2; State = @{ Version = '0.0.0'; Installer = @(); Locale = @() } } | ConvertTo-Yaml -OutFile "$dir/Log_1.yaml"
      $Global:DumplingsOutput = "$dir/Outputs"
      $pub = & "$root/Conformance/task-migrations/New-OfflineLocalPublication.ps1" -RepoPath "$work/repo"
      $ctx = New-DumplingsPackageTaskContext -Properties @{ Name = $Package; Path = $dir; Services = @{ publish = @($pub) } }
      $contexts.Add($ctx)
      & $ctx.ScriptPath -Context $ctx 6>$null
      return @{
        Context = $ctx
        YAML    = Read-WinGetLocalManifests -PackageIdentifier $Package -Path "$dir/Outputs/WinGet/$Package/offline-pub"
      }
    }
  }

  It '<Package> selects the frozen release and preserves the whole dry manifest' -ForEach $cases {
    $names = 'DumplingsCache', 'DumplingsOutput', 'DumplingsPreference', 'DumplingsStorage'
    $saved = @{}
    foreach ($name in $names) {
      $value = Get-Variable -Name $name -Scope Global -ErrorAction Ignore
      if ($value) { $saved[$name] = $value.Value }
    }
    $contexts = [Collections.Generic.List[object]]::new()
    try {
      $work = (New-Item -ItemType Directory (Join-Path $TestDrive ([guid]::NewGuid()))).FullName
      $source = [IO.File]::ReadAllText("$root/Tasks/$Package/Script.ps1").ReplaceLineEndings("`n").TrimEnd()
      $config = [IO.File]::ReadAllText("$root/Tasks/$Package/Config.yaml").ReplaceLineEndings("`n")
      $oldTail = Get-ReleaseListIceTail $Fixture
      $newTail = Get-ReleaseListIceTail $Fixture -Migrated
      $legacy = Get-GitHubIceLegacyConfig $Package $Fixture.Repository
      $ice = Get-ReleaseListIceConfig $Fixture $legacy
      $isCustomNotes = [bool]$Fixture.CustomNotes
      if ($isCustomNotes) {
        ($config -replace '(?m)^StateFormat:\s*2\n', '') | Should -BeExactly ($ice -replace '(?m)^StateFormat:\s*2\n', '')
        $before = $source
        $after = $source
      } elseif ($Plan) {
        ($config -replace '(?m)^StateFormat:\s*2\n', '') | Should -BeExactly ($legacy -replace '(?m)^StateFormat:\s*2\n', '')
        $source.EndsWith($oldTail, [StringComparison]::Ordinal) | Should -BeTrue
        $before = $source
        $after = $source.Substring(0, $source.Length - $oldTail.Length) + $newTail
        Get-GitHubIceTextHash $before | Should -BeExactly $Fixture.BeforeSha256
      } else {
        ($config -replace '(?m)^StateFormat:\s*2\n', '') | Should -BeExactly ($ice -replace '(?m)^StateFormat:\s*2\n', '')
        $source.EndsWith($newTail, [StringComparison]::Ordinal) | Should -BeTrue
        $before = $source.Substring(0, $source.Length - $newTail.Length) + $oldTail
        $after = $source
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
      $refs = @(foreach ($entry in $Fixture.ReferenceInstallers) {
          $index++
          $entry + @{ InstallerUrl = "https://example.invalid/old/$index.exe"; InstallerSha256 = 'A' * 64 }
        })
      ($identity + @{ ManifestType = 'installer'; Installers = $refs }) |
        ConvertTo-Yaml -OutFile "$leaf/$Package.installer.yaml"
      foreach ($locale in $Fixture.ReferenceLocales) {
        ($identity + @{
          ManifestType    = ($locale -ceq $Fixture.ReferenceLocale ? 'defaultLocale' : 'locale')
          PackageLocale = $locale; Publisher = 'Offline publisher'; PackageName = 'Offline package'; License = 'MIT'
          ShortDescription = 'Offline fixture.'; ReleaseNotes = 'Must not carry forward.'
          ReleaseNotesUrl = 'https://example.invalid/old-notes'
        }) | ConvertTo-Yaml -OutFile "$leaf/$Package.locale.$locale.yaml"
      }

      $list = @($Fixture.Releases | ForEach-Object { [pscustomobject]$_ })
      $release = $list.Where({ [string]$_.id -ceq $Fixture.ReleaseId }, 'First')[0]
      $release.published_at = [datetimeoffset]$release.published_at
      $release.assets = @($release.assets | ForEach-Object { [pscustomobject]$_ })
      $body = 'Publisher **notes** for this version.'
      if ($Fixture.Custom) { $body += "`n`n### Downloads`n`n#### Checksums`n`nDownload-only sentinel.`n`n### Fixed`n`nNotes after the download block." }
      if ($Capture) {
        $releases = @(Get-Content -LiteralPath "$Capture/$Package.json" -Raw | ConvertFrom-Json -AsHashtable)
        $body = $releases.Where({ [string]$_.id -ceq $Fixture.ReleaseId }, 'First')[0].body
        Get-GitHubIceTextHash $body | Should -BeExactly $Fixture.BodySha256
      }
      Add-Member -InputObject $release -NotePropertyName body -NotePropertyValue $body
      $probe = @{ Discovery = $list; Retry = $null; Results = [Collections.Generic.List[object]]::new() }
      $pinned = $release.url
      Mock Invoke-GitHubApi {
        $Uri.AbsoluteUri | Should -BeExactly $Fixture.Discovery
        return $probe.Discovery
      }
      Mock Invoke-GitHubApi -ModuleName TaskIce {
        $Uri.AbsoluteUri | Should -BeExactly $pinned
        return $probe.Retry
      }
      Mock Invoke-GitHubApi -ModuleName WinGetGitHubRepo { throw 'Unexpected repository HTTP' }
      Mock Invoke-RestMethod -ModuleName Network.GitHub { throw 'Unexpected live HTTP' }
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
        $probe.Results.Add(@{ Target = $Itm.Target; Notes = $Vals.ReleaseNotes; Outcome = $outcome })
        return $outcome
      }.GetNewClosure()
      Register-DumplingsTaskDeliveryProvider -Kind 'Publication' -Handlers $wrappedPubProvider

      $new = Invoke-ReleaseListIceReplay -Name After -ScriptText $after -ConfigText $ice -Ice
      if (-not $isCustomNotes) {
        $old = Invoke-ReleaseListIceReplay -Name Before -ScriptText $before -ConfigText $legacy
        Test-ObjectValueEqual $old.YAML $new.YAML | Should -BeTrue
        Test-ObjectValueEqual @(ConvertTo-AlternateGitHubIceInstallerFixture $old.Context.CurrentState.Installer) $Fixture.Installers | Should -BeTrue
      }
      Test-ObjectValueEqual @(ConvertTo-AlternateGitHubIceInstallerFixture $new.Context.CurrentState.Installer) $Fixture.Installers | Should -BeTrue
      $actual = $new.YAML | ConvertFrom-WinGetManifestYaml
      Compare-Object @($Fixture.Installers.InstallerUrl | Sort-Object -Unique) @($actual.Installers.InstallerUrl | Sort-Object -Unique) -CaseSensitive |
        Should -BeNullOrEmpty
      $notes = (ConvertFrom-Yaml -Yaml $new.YAML.Locale[$Fixture.Locale]).ReleaseNotes
      $notes | Should -Not -BeNullOrEmpty
      if ($Fixture.Custom) {
        $notes | Should -Not -Match '(?im)^Downloads\s*$'
        if (!$Capture) {
          $notes | Should -Not -Match 'Download-only sentinel.'
          $notes | Should -Match 'Notes after the download block.'
        }
      }
      $urlLocale = if ($Fixture.SplitUrl) { 'en-US' } elseif ($Fixture.DefaultUrl) { $Fixture.ReferenceLocale } else { $Fixture.Locale }
      (ConvertFrom-Yaml -Yaml $new.YAML.Locale[$urlLocale]).ReleaseNotesUrl | Should -BeExactly $release.html_url
      $new.Context.IceSnapshot.MissingFields | Should -BeNullOrEmpty

      $release.body = ' '
      if ($Fixture.SortStable) {
        $probe.Discovery = @([pscustomobject]@{ id = 999; tag_name = 'v999.0.0'; draft = $false; prerelease = $true }) + $list
      }
      $newMissing = Invoke-ReleaseListIceReplay -Name AfterMissing -ScriptText $after -ConfigText $ice -Ice
      if (-not $isCustomNotes) {
        $oldMissing = Invoke-ReleaseListIceReplay -Name BeforeMissing -ScriptText $before -ConfigText $legacy
        Test-ObjectValueEqual $oldMissing.YAML $newMissing.YAML | Should -BeTrue
      }
      $newMissing.YAML.Locale.Values | ForEach-Object { (ConvertFrom-Yaml -Yaml $_).ReleaseNotes | Should -BeNullOrEmpty }
      $newMissing.YAML.Installer | Should -BeExactly $new.YAML.Installer
      $task = $newMissing.Context
      $task.IceSnapshot.MissingFields | Should -Be @('ReleaseNotes')
      $task.IceSnapshot.Lookup.ReleaseId | Should -BeExactly $Fixture.ReleaseId
      $task.IceSnapshot.Lookup.Tag | Should -BeExactly $release.tag_name
      Should -Invoke Invoke-GitHubApi -ModuleName TaskIce -Times 0 -Exactly

      $Global:DumplingsPreference.Dry = $false
      $Global:DumplingsPreference.EnableSubmit = $false
      try { Write-DumplingsTaskSnapshot -Context $task -CurrentState $task.CurrentState }
      finally {
        $Global:DumplingsPreference.Dry = $true
        $Global:DumplingsPreference.EnableSubmit = $true
      }
      $hashes = @(Get-ChildItem -LiteralPath "$work/AfterMissing" -Filter '*.yaml' | Get-FileHash)
      $pub = & "$root/Conformance/task-migrations/New-OfflineLocalPublication.ps1" -RepoPath "$work/repo"
      $task = New-DumplingsPackageTaskContext -Properties @{ Name = $Package; Path = "$work/AfterMissing"; Services = @{ publish = @($pub) } }
      $contexts.Add($task)
      $probe.Retry = [pscustomobject]@{ id = $release.id; url = $pinned; tag_name = "$($release.tag_name).1"; body = 'Wrong release.' }
      Invoke-DumplingsTaskIce -Context $task -RunId wrongTag
      $probe.Results.Count | Should -Be 0
      $probe.Retry.tag_name = $release.tag_name
      $probe.Retry.id++
      Invoke-DumplingsTaskIce -Context $task -RunId wrongId
      $probe.Results.Count | Should -Be 0
      $probe.Retry.id = $release.id
      $probe.Retry.body = 'Late **notes** for the pinned release.'
      if ($Fixture.Custom) { $probe.Retry.body += "`n`n### Downloads`n`nDownload-only sentinel." }
      Invoke-DumplingsTaskIce -Context $task -RunId late
      $probe.Results.Count | Should -Be 1
      $probe.Results[0].Outcome | Should -BeExactly 'DryRun'
      $probe.Results[0].Target.PackageIdentifier | Should -BeExactly $Package
      $probe.Results[0].Target.PackageVersion | Should -BeExactly $Fixture.Version
      $probe.Results[0].Target.PackageLocale | Should -BeExactly $Fixture.Locale
      $probe.Results[0].Notes | Should -BeExactly 'Late notes for the pinned release.'
      Compare-Object $hashes @(Get-ChildItem -LiteralPath "$work/AfterMissing" -Filter '*.yaml' | Get-FileHash) -Property Path, Hash |
        Should -BeNullOrEmpty
      Should -Invoke Invoke-GitHubApi -Times ($isCustomNotes ? 2 : 4) -Exactly
      Should -Invoke Invoke-GitHubApi -ModuleName TaskIce -Times 3 -Exactly
      Should -Invoke Invoke-GitHubApi -ModuleName WinGetGitHubRepo -Times 0 -Exactly
    } finally {
      if ($savedPubProvider) { Register-DumplingsTaskDeliveryProvider -Kind 'Publication' -Handlers $savedPubProvider }
      foreach ($ctx in $contexts) { $ctx.ArtifactOwner.Dispose() }
      foreach ($name in $names) {
        if ($saved.ContainsKey($name)) { Set-Variable -Name $name -Scope Global -Value $saved[$name] }
        else { Remove-Variable -Name $name -Scope Global -ErrorAction Ignore }
      }
    }
  }
}
