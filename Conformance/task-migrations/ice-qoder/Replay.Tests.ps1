#Requires -Version 7.6
# SPDX-License-Identifier: MIT

Describe 'Qoder CLI Ice dry manifest replay (<Package>)' -Tag Offline -Skip:(-not $IsWindows) -ForEach @(
  @{ Package = 'Alibaba.QoderCLI'; Locale = 'en-US'; Language = 'en'; Domain = 'com'; RootUrl = 'https://qoder-ide.oss-accelerate.aliyuncs.com/qodercli'; Binary = 'qodercli' }
  @{ Package = 'Alibaba.QoderCLI.CN'; Locale = 'zh-CN'; Language = 'zh'; Domain = 'cn'; RootUrl = 'https://static.qoder.com.cn/qoder-cli-cn'; Binary = 'qoderclicn' }
) {
  BeforeAll {
    $root = [IO.Path]::GetFullPath("$PSScriptRoot/../../..")
    Import-Module PowerHTML, powershell-yaml -ErrorAction Stop
    Import-Module "$root/Core/Libraries/Logging.psm1" -Global
    . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package
    $source = "$root/Tasks/$Package"
    $submission = (Get-Command Send-WinGetManifest).Module
    $savedLogin = & $submission { $Script:GitHubTokenUsername }
    $globalNames = 'DumplingsPreference', 'DumplingsStorage', 'DumplingsOutput', 'DumplingsCache'
    $savedGlobals = @{}
    foreach ($name in $globalNames) {
      $variable = Get-Variable -Name $name -Scope Global -ErrorAction Ignore
      if ($variable) { $savedGlobals[$name] = $variable.Value }
    }

    function Format-QoderChangelogCard ($Title, $Notes) {
      "<div class='update update-container'><div class='group'><div data-component-part='update-description'>$Title</div></div><div data-component-part='update-content'><p>$Notes</p></div></div>"
    }
  }

  AfterAll {
    & $submission { param($Login) $Script:GitHubTokenUsername = $Login } $savedLogin
    foreach ($name in $globalNames) {
      if ($savedGlobals.ContainsKey($name)) { Set-Variable -Name $name -Scope Global -Value $savedGlobals[$name] }
      else { Remove-Variable -Name $name -Scope Global -ErrorAction Ignore }
    }
  }

  It '<Case>' -ForEach @(
    @{ Case = 'exact CLI card wins over adjacent and wrong-product cards'; Exact = $true; Version = '1.1.10' }
    @{ Case = 'adjacent CLI version and wrong product alone leave notes pending'; Version = '1.1.10' }
    @{ Case = 'exact CLI card on a wrong-language page leaves notes pending'; Exact = $true; WrongLanguage = $true; Version = '1.1.10' }
    @{ Case = 'pending CLI notes remain separate from the newer dry manifest'; Exact = $true; Pending = $true; Version = '1.1.100' }
  ) {
    $dir = (New-Item -ItemType Directory (Join-Path $TestDrive ([guid]::NewGuid()))).FullName
    Copy-Item -LiteralPath "$source/Config.yaml", "$source/Script.ps1", "$source/Ice.ps1" -Destination $dir
    @{ Version = ($Pending ? '1.1.10' : '1.1.9'); Installer = @(); Locale = @() } | ConvertTo-Yaml -OutFile "$dir/State.yaml"
    $Global:DumplingsOutput = "$dir/output"
    $Global:DumplingsCache = (New-Item -ItemType Directory "$dir/cache").FullName
    $Global:DumplingsStorage = [hashtable]::Synchronized(@{
        __DumplingsWinGetSubmissionClaims = [Collections.Concurrent.ConcurrentDictionary[string, string]]::new([StringComparer]::OrdinalIgnoreCase)
      })
    $Global:DumplingsPreference = @{
      EnableSubmit = $true; Dry = $true; EnableWrite = $true; EnableMessage = $false
      SkipInstallerAnalysis = $true; LocalRepoPath = "$dir/repo"; WinGetOriginRepoOwner = 'offline'
    }

    $installers = @(foreach ($arch in 'x64', 'arm64') {
        [ordered]@{
          Architecture = $arch; InstallerType = 'zip'; NestedInstallerType = 'portable'
          InstallerUrl = "https://example.invalid/$Binary-$arch.zip"; InstallerSha256 = 'C' * 64
          NestedInstallerFiles = @(@{ RelativeFilePath = "$Binary.exe"; PortableCommandAlias = 'qodercli' })
        }
      })
    $default = [ordered]@{ PackageLocale = 'en-US'; PackageName = 'Qoder CLI'; Publisher = 'Offline fixture'; License = 'Proprietary'; ShortDescription = 'Offline release fixture.'; ReleaseNotes = 'Stale English notes.' }
    $locales = @([ordered]@{ PackageLocale = 'zh-CN'; Description = 'Chinese locale fixture.'; ReleaseNotes = 'Stale Chinese notes.' })
    $leaf = Get-WinGetLocalPackagePath -PackageIdentifier $Package -PackageVersion '1.1.9' -RootPath "$dir/repo/manifests"
    $null = New-Item -ItemType Directory $leaf -Force
    New-WinGetManifestModel -PackageIdentifier $Package -PackageVersion '1.1.9' -ManifestVersion '1.28.0' -InstallerDefaults ([ordered]@{}) -Installers $installers -DefaultLocalization $default -Localizations $locales |
      ConvertTo-WinGetManifestYaml | Add-WinGetLocalManifests -PackageIdentifier $Package -Path $leaf | Out-Null

    if ($Pending) {
      $taskConfig = Get-Content -LiteralPath "$dir/Config.yaml" -Raw | ConvertFrom-Yaml
      $target = @{
        PackageIdentifier = $Package; PackageVersion = '1.1.10'; SourceVersion = '1.1.10'; PackageLocale = $Locale
        Repository = Get-WinGetSubmissionRepository -Config $taskConfig -IceBinding
      }
      @{ PendingMetadata = @(@{
            SnapshotId = 1; Target = $target; Lookup = @{}; PendingFields = @('ReleaseNotes'); RemainingRuns = 2; Values = @{}; LastRunId = 'previous'
          }) 
      } | ConvertTo-Yaml -OutFile "$dir/Data.yaml"
    }
    $task = New-DumplingsPackageTaskContext -Properties @{ Name = $Package; Path = $dir }

    $oldNotes = "Notes for $Package 1.1.10."
    $newNotes = "Notes for $Package 1.1.100."
    $htmlLanguage = if ($WrongLanguage) { $Language -ceq 'en' ? 'zh' : 'en' } else { $Language }
    $cards = @(Format-QoderChangelogCard 'QoderWake CLI 1.1.10' 'Wrong product.'
      Format-QoderChangelogCard 'CLI 1.1.100' $newNotes
      if ($Exact) { Format-QoderChangelogCard 'CLI 1.1.10' $oldNotes })
    $manifestUrl = "$RootUrl/channels/manifest.json"
    $changelogUrl = "https://changelog.qoder.$Domain/cli"
    $urls = @{ x64 = "$RootUrl/releases/$Version/$Binary-windows-x64.zip"; arm64 = "$RootUrl/releases/$Version/$Binary-windows-arm64.zip" }
    $calls = [Collections.Generic.List[string]]::new()
    Mock Invoke-RestMethod {
      if ($Uri.AbsoluteUri -cne $manifestUrl) { throw "Unexpected discovery request: $Uri" }
      $calls.Add('manifest')
      @{
        latest = $Version; published_at = [datetimeoffset]'2026-10-01T01:01:00+02:00'
        files = @(
          @{ os = 'windows'; arch = 'amd64'; url = "$RootUrl/releases/$Version/legacy.zip" }
          @{ os = 'windows'; arch = 'amd64'; url = $urls.x64 }
          @{ os = 'windows'; arch = 'arm64'; url = $urls.arm64 }
        )
      }
    }
    Mock Invoke-WebRequest -ModuleName TaskIce {
      if ($Uri.AbsoluteUri -cne $changelogUrl -or $MaximumRedirection -ne 0) { throw "Unexpected Ice request: $Uri" }
      $calls.Add('notes')
      @{ Content = "<html lang='$htmlLanguage'><body>$($cards -join '')</body></html>" }
    }
    Mock Submit-DumplingsIceMetadata -ModuleName WinGetSubmission {
      if (!$Global:DumplingsPreference.Dry) { throw 'Pending delivery is not dry.' }
      $calls.Add('delivery')
      'DryRun'
    }
    Mock Get-WinGetGitHubApiTokenUser -ModuleName WinGetSubmission { @{ login = 'offline' } }
    Mock Get-WinGetGitHubBranch -ModuleName WinGetSubmission { throw 'Unexpected remote repository lookup' }
    Mock Invoke-GitHubApi -ModuleName WinGetSubmission { throw 'Unexpected GitHub request' }
    Mock Get-WebResponseHeader -ModuleName WinGetManifestUpdate { throw 'Unexpected release date lookup' }
    Mock Register-PackageTaskInstallerSignature -ModuleName WinGetManifestUpdate {}
    Mock New-TempFile -ModuleName WinGetManifestUpdate { Join-Path $Global:DumplingsCache ([guid]::NewGuid().ToString()) }
    Mock Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate {
      if ($Uri.AbsoluteUri -cnotin $urls.Values) { throw "Unexpected installer: $Uri" }
      [IO.File]::WriteAllText($DestinationPath, "Frozen installer for $($Uri.AbsoluteUri)")
      @{ DestinationPath = $DestinationPath }
    }

    $before = @(Get-ChildItem -LiteralPath $dir -Filter '*.yaml' -Recurse | Get-FileHash)
    try {
      if ($Pending) { Invoke-DumplingsTaskIce -Context $task -RunId 'dry-replay' }
      & $task.ScriptPath -Context $task
    } finally { $task.ArtifactOwner.Dispose() }

    $calls.ToArray() | Should -Be @(if ($Pending) { 'notes'; 'delivery' }; 'manifest'; 'notes')
    Should -Invoke Submit-DumplingsIceMetadata -ModuleName WinGetSubmission -Times ([int][bool]$Pending) -Exactly -ParameterFilter {
      $Item.Target.PackageLocale -ceq $Locale -and $Item.Target.SourceVersion -ceq '1.1.10' -and $Values.Count -eq 1 -and $Values.ReleaseNotes -ceq $oldNotes
    }
    Should -Invoke Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate -Times 2 -Exactly
    $task.SourceInputCursor | Should -BeNullOrEmpty
    $task.IceSnapshot.Target.PackageLocale | Should -BeExactly $Locale
    $expectedNotes = if ($Exact -and !$WrongLanguage) { $Pending ? $newNotes : $oldNotes }
    $task.IceSnapshot.MissingFields | Should -Be @(if (!$expectedNotes) { 'ReleaseNotes' })
    $after = @(Get-ChildItem -LiteralPath $dir -Filter '*.yaml' -Recurse | Where-Object FullName -NotLike "$dir*output*" | Get-FileHash)
    Compare-Object $before $after -Property Path, Hash | Should -BeNullOrEmpty

    $dry = "$Global:DumplingsOutput/WinGet/$Package"
    @(Get-ChildItem -LiteralPath $dry -Directory -Name) | Should -Be @($Version)
    $manifest = Read-WinGetLocalManifests -PackageIdentifier $Package -Path "$dry/$Version" | ConvertFrom-WinGetManifestYaml
    $manifest.PackageVersion | Should -BeExactly $Version
    $manifest.Installers | Should -HaveCount 2
    foreach ($entry in $manifest.Installers) {
      $url = $urls[$entry.Architecture]
      $entry.InstallerUrl | Should -BeExactly $url
      $entry.InstallerSha256 | Should -BeExactly ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes("Frozen installer for $url"))))
      $entry.InstallerType | Should -BeExactly 'zip'
      $entry.NestedInstallerType | Should -BeExactly 'portable'
      $entry.NestedInstallerFiles[0].RelativeFilePath | Should -BeExactly "$Binary.exe"
      ([datetime]$entry.ReleaseDate).ToString('yyyy-MM-dd') | Should -BeExactly '2026-09-30'
    }
    foreach ($localization in @($manifest.DefaultLocalization) + $manifest.Localizations) {
      if ($localization.PackageLocale -ceq $Locale -and $expectedNotes) {
        $localization.ReleaseNotes | Should -BeExactly $expectedNotes
      } else {
        $localization.ReleaseNotes | Should -BeNullOrEmpty
      }
    }
  }
}
