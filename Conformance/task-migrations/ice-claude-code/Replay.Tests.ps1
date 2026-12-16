#Requires -Version 7.6
# SPDX-License-Identifier: MIT

Describe 'Claude Code Latest offline Ice replay' -Tag Offline -Skip:(-not $IsWindows) {
  BeforeAll {
    $root = [IO.Path]::GetFullPath("$PSScriptRoot/../../..")
    Import-Module PowerHTML, powershell-yaml -ErrorAction Stop
    Import-Module "$root/Core/Libraries/Logging.psm1" -Global
    . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package, Content.Html, Content.Format
    $package = 'Anthropic.ClaudeCode'
    $taskName = "$package#Latest"
    $source = "$root/Tasks/$taskName"
    $prefix = 'https://downloads.claude.ai/claude-code-releases/'
    $notesUrl = 'https://github.com/anthropics/claude-code/blob/HEAD/CHANGELOG.md'
    $changelogUrl = 'https://raw.githubusercontent.com/anthropics/claude-code/HEAD/CHANGELOG.md'
    $hashes = @{ x64 = 'a' * 64; arm64 = 'b' * 64 }
    $reference = (Get-Content "$root/Conformance/task-state/explicit-state.v1.json" -Raw | ConvertFrom-Json -AsHashtable).referenceManifest
    $submission = (Get-Command Send-WinGetManifest).Module
    $savedLogin = & $submission { $Script:GitHubTokenUsername }
    $savedGlobals = @{}
    foreach ($name in 'DumplingsPreference', 'DumplingsStorage', 'DumplingsOutput', 'DumplingsCache') {
      $variable = Get-Variable -Name $name -Scope Global -ErrorAction Ignore
      if ($variable) { $savedGlobals[$name] = $variable.Value }
    }
  }

  AfterAll {
    & $submission { param($Login) $Script:GitHubTokenUsername = $Login } $savedLogin
    foreach ($name in 'DumplingsPreference', 'DumplingsStorage', 'DumplingsOutput', 'DumplingsCache') {
      if ($savedGlobals.ContainsKey($name)) { Set-Variable -Name $name -Scope Global -Value $savedGlobals[$name] }
      else { Remove-Variable -Name $name -Scope Global -ErrorAction Ignore }
    }
  }

  It '<Case>' -ForEach @(
    @{ Case = 'new release chooses the exact heading after a longer adjacent version'; Version = '2.1.5'; HasShortHeading = $true; Notes = '- Notes for 2.1.5.'; Anchor = '#215' }
    @{ Case = 'new release without an exact heading emits the fallback and leaves notes pending'; Version = '2.1.5'; HasShortHeading = $false }
    @{ Case = 'a changelog failure still emits the fallback and leaves notes pending'; Version = '2.1.5'; ChangelogUnavailable = $true }
    @{ Case = 'pending notes target the older version while discovery submits the new one'; Version = '2.1.50'; HasShortHeading = $true; Notes = '- Notes for 2.1.50.'; Anchor = '#2150'; Pending = $true }
  ) {
    $dir = (New-Item -ItemType Directory (Join-Path $TestDrive ([guid]::NewGuid()))).FullName
    Copy-Item -LiteralPath "$source/Config.yaml", "$source/Script.ps1", "$source/Ice.ps1" -Destination $dir
    @{ Version = ($Pending ? '2.1.5' : '2.1.4'); Installer = @(); Locale = @() } | ConvertTo-Yaml -OutFile "$dir/State.yaml"

    $Global:DumplingsOutput = "$dir/output"
    $Global:DumplingsCache = (New-Item -ItemType Directory "$dir/cache").FullName
    $Global:DumplingsStorage = [hashtable]::Synchronized(@{
        __DumplingsWinGetSubmissionClaims = [Collections.Concurrent.ConcurrentDictionary[string, string]]::new([StringComparer]::OrdinalIgnoreCase)
      })
    $Global:DumplingsPreference = @{
      EnableSubmit = $true; Dry = $true; EnableWrite = $true; EnableMessage = $false
      SkipInstallerAnalysis = $true; LocalRepoPath = "$dir/repo"; WinGetOriginRepoOwner = 'offline'
    }
    $template = Copy-Object $reference
    $template.PackageIdentifier = $package
    $template.PackageVersion = '2.1.4'
    $template.Installers += @{ Architecture = 'arm64'; InstallerUrl = 'https://example.invalid/reference-arm64.exe'; InstallerSha256 = 'D' * 64 }
    $leaf = Get-WinGetLocalPackagePath -PackageIdentifier $package -PackageVersion $template.PackageVersion -RootPath "$dir/repo/manifests"
    $null = New-Item -ItemType Directory $leaf -Force
    $template | ConvertTo-Yaml -OutFile "$leaf/$package.yaml"

    if ($Pending) {
      $taskConfig = Get-Content -LiteralPath "$dir/Config.yaml" -Raw | ConvertFrom-Yaml
      $target = @{
        PackageIdentifier = $package; PackageVersion = '2.1.5'; SourceVersion = '2.1.5'; PackageLocale = 'en-US'
        Repository = Get-WinGetSubmissionRepository -Config $taskConfig -IceBinding
      }
      @{ PendingMetadata = @(@{
            SnapshotId = 1; Target = $target; Lookup = @{}; PendingFields = @('ReleaseNotes')
            RemainingRuns = 2; Values = @{}; LastRunId = 'previous'
          }) 
      } | ConvertTo-Yaml -OutFile "$dir/Data.yaml"
    }
    $task = New-DumplingsPackageTaskContext -Properties @{ Name = $taskName; Path = $dir }

    $changelog = @('# Changelog', '## 2.1.50', '- Notes for **2.1.50**.')
    if ($HasShortHeading) { $changelog += '## 2.1.5', '- Notes for **2.1.5**.' }
    $changelog += '## 2.1.4', '- Stale notes.'
    $calls = [Collections.Generic.List[string]]::new()
    Mock Invoke-WebRequest {
      if ($Uri.AbsoluteUri -cne "${prefix}latest") { throw "Unexpected request: $Uri" }
      $calls.Add('latest')
      @{ Content = "$Version`r`n" }
    }
    Mock Invoke-RestMethod {
      if ($Uri.AbsoluteUri -cne "$prefix$Version/manifest.json") { throw "Unexpected request: $Uri" }
      $calls.Add('manifest')
      @{
        buildDate = [datetimeoffset]'2026-01-11T01:02:00+02:00'
        platforms = @{ 'win32-x64' = @{ checksum = $hashes.x64 }; 'win32-arm64' = @{ checksum = $hashes.arm64 } }
      }
    }
    Mock Invoke-RestMethod -ModuleName TaskIce {
      if ($Uri.AbsoluteUri -cne $changelogUrl) { throw "Unexpected Ice request: $Uri" }
      $calls.Add('changelog')
      if ($ChangelogUnavailable) { throw 'Frozen changelog request failure' }
      $changelog -join "`n"
    }
    Mock Submit-DumplingsIceMetadata -ModuleName WinGetSubmission {
      if (!$Global:DumplingsPreference.Dry) { throw 'Pending delivery is not dry.' }
      $calls.Add('delivery')
      'DryRun'
    }
    Mock Get-WinGetGitHubApiTokenUser -ModuleName WinGetSubmission { @{ login = 'offline' } }
    Mock Get-WinGetGitHubBranch -ModuleName WinGetSubmission { throw 'Unexpected remote repository lookup' }
    Mock Invoke-GitHubApi -ModuleName WinGetSubmission { throw 'Unexpected GitHub request' }
    Mock Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate { throw 'A declared checksum must not trigger a download' }
    Mock Get-WebResponseHeader -ModuleName WinGetManifestUpdate { throw 'Unexpected release date lookup' }

    $before = @(Get-ChildItem -LiteralPath $dir -Filter '*.yaml' -Recurse | Get-FileHash)
    try {
      if ($Pending) { Invoke-DumplingsTaskIce -Context $task -RunId 'dry-replay' }
      & $task.ScriptPath -Context $task
    } finally { $task.ArtifactOwner.Dispose() }

    $calls.ToArray() | Should -Be @(if ($Pending) { 'changelog'; 'delivery' }; 'latest'; 'manifest'; 'changelog')
    Should -Invoke Submit-DumplingsIceMetadata -ModuleName WinGetSubmission -Times ([int][bool]$Pending) -Exactly -ParameterFilter {
      $Item.Target.SourceVersion -ceq '2.1.5' -and $Values.Count -eq 1 -and $Values.ReleaseNotes -ceq '- Notes for 2.1.5.'
    }
    Should -Invoke Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate -Times 0 -Exactly
    $task.SourceInputCursor | Should -BeNullOrEmpty
    $task.Status | Should -Contain 'Updated'
    $task.IceSnapshot.Target.SourceVersion | Should -BeExactly $Version
    $task.IceSnapshot.Lookup.Count | Should -Be 0
    $task.IceSnapshot.MissingFields | Should -Be @(if (!$Notes) { 'ReleaseNotes' })
    $after = @(Get-ChildItem -LiteralPath $dir -Filter '*.yaml' -Recurse | Where-Object FullName -NotLike "$dir*output*" | Get-FileHash)
    Compare-Object $before $after -Property Path, Hash | Should -BeNullOrEmpty

    # Compare the dry bytes against the established manifest projection of the frozen inputs.
    $template.PackageVersion = $Version
    $template.ManifestVersion = '1.28.0'
    $template.ReleaseDate = '2026-01-10'
    $template.ReleaseNotesUrl = $notesUrl + $Anchor
    if ($Notes) { $template.ReleaseNotes = $Notes }
    foreach ($entry in $template.Installers) {
      $entry.InstallerUrl = "$prefix$Version/win32-$($entry.Architecture)/claude.exe"
      $entry.InstallerSha256 = $hashes[$entry.Architecture].ToUpperInvariant()
    }
    $expected = (New-Item -ItemType Directory "$dir/expected").FullName
    $template | ConvertTo-Yaml | ConvertFrom-WinGetManifestYaml | ConvertTo-WinGetManifestYaml |
      Add-WinGetLocalManifests -PackageIdentifier $package -Path $expected | Out-Null
    $dry = "$Global:DumplingsOutput/WinGet/$package/$Version"
    $files = @(Get-ChildItem -LiteralPath $expected -Name -Filter '*.yaml' | Sort-Object)
    @(Get-ChildItem -LiteralPath $dry -Name -Filter '*.yaml' | Sort-Object) | Should -Be $files
    Test-Path -LiteralPath "$Global:DumplingsOutput/WinGet/$package/2.1.5" | Should -Be ($Version -ceq '2.1.5')
    foreach ($file in $files) {
      (Get-FileHash -LiteralPath "$dry/$file").Hash | Should -BeExactly (Get-FileHash -LiteralPath "$expected/$file").Hash
    }
  }
}
