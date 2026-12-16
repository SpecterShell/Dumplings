#Requires -Version 7.6
# SPDX-License-Identifier: MIT

Describe 'Test-TaskMetadataPreview utility' -Tag Unit, Offline {
  BeforeAll {
    $Script:RepoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
    $Script:PreviewScript = Join-Path $Script:RepoRoot 'Utilities/Testing/Test-TaskMetadataPreview.ps1'
    . (Join-Path $Script:RepoRoot 'Utilities/Testing/Import-DumplingsTestPlugins.ps1') -Plugin @('Task.Commands', 'Network.Web')
  }

  It 'previews Ice.ps1, multi-locale ReleaseTime ownership, schema limits, and surrogate-safe truncation' {
    $TasksRoot = Join-Path $TestDrive 'tasks-preview'
    $TaskDir = Join-Path $TasksRoot 'Contoso.App'
    $null = New-Item -Path $TaskDir -ItemType Directory -Force

    Set-Content -LiteralPath (Join-Path $TaskDir 'Config.yaml') -Value @'
Type: PackageTask
WinGetIdentifier: Contoso.App
StateFormat: 2
Ice:
  Locales:
    - en-US
    - zh-CN
  Fields:
    - ReleaseNotes
    - ReleaseNotesUrl
    - ReleaseTime
  RetryRuns: 3
'@
    Set-Content -LiteralPath (Join-Path $TaskDir 'Ice.ps1') -Value @'
param($Target, $Lookup, $Fields, $Response)
$res = [ordered]@{}
if ('ReleaseNotes' -in $Fields) {
  if ($Target.PackageLocale -eq 'en-US') {
    $res.ReleaseNotes = ('A' * 10005)
  } else {
    $res.ReleaseNotes = '1234' + [char]::ConvertFromUtf32(0x1F600) + '5678'
  }
}
if ('ReleaseNotesUrl' -in $Fields) {
  $res.ReleaseNotesUrl = if ($Target.PackageLocale -eq 'en-US') { 'https://example.test/' + ('x' * 2040) } else { 'https://example.test/zh' }
}
if ('ReleaseTime' -in $Fields) {
  $res.ReleaseTime = '2026-12-16T00:00:00Z'
}
return $res
'@

    $Summary = & $Script:PreviewScript -Name 'Contoso.App' -TasksRoot $TasksRoot -PackageVersion '2.0.0' -PreviewLength 5 -NoPluginImport
    $Summary.TaskName | Should -BeExactly 'Contoso.App'
    $Summary.PackageIdentifier | Should -BeExactly 'Contoso.App'
    $Summary.Locales.Count | Should -Be 2

    $En = $Summary.Locales[0]
    $En.Locale | Should -BeExactly 'en-US'
    $En.FieldsRequested | Should -Be @('ReleaseNotes', 'ReleaseNotesUrl', 'ReleaseTime')
    $En.ReleaseNotesLength | Should -Be 10005
    $En.ExceedsReleaseNotesLimit | Should -BeTrue
    $En.ExceedsReleaseNotesUrlLimit | Should -BeTrue
    $En.ReleaseTime | Should -BeLike '2026-12-16T00:00:00*'
    $En.Error | Should -BeNullOrEmpty

    # Second locale does NOT request ReleaseTime, and preview truncation at 5 does not split UTF-16 surrogate pair at index 4..5!
    $Zh = $Summary.Locales[1]
    $Zh.Locale | Should -BeExactly 'zh-CN'
    $Zh.FieldsRequested | Should -Be @('ReleaseNotes', 'ReleaseNotesUrl')
    $Zh.ReleaseTime | Should -BeNullOrEmpty
    $Zh.ExceedsReleaseNotesLimit | Should -BeFalse
    $Zh.ExceedsReleaseNotesUrlLimit | Should -BeFalse
    $Zh.ReleaseNotesPreview | Should -BeExactly '1234...'

    # -AsJson outputs valid JSON
    $JsonText = & $Script:PreviewScript -Name 'Contoso.App' -TasksRoot $TasksRoot -PackageVersion '2.0.0' -AsJson -NoPluginImport
    $Parsed = $JsonText | ConvertFrom-Json
    $Parsed.PackageIdentifier | Should -BeExactly 'Contoso.App'
    $Parsed.Locales.Count | Should -Be 2
  }

  It 'supports GitHubReleaseBody in -OfflineOnly mode and rejects arbitrary Ice.ps1 under -OfflineOnly' {
    $TasksRoot = Join-Path $TestDrive 'tasks-offline'
    $GhDir = Join-Path $TasksRoot 'Example.GitHubApp'
    $CustomDir = Join-Path $TasksRoot 'Example.CustomIce'
    $null = New-Item -Path $GhDir, $CustomDir -ItemType Directory -Force

    Set-Content -LiteralPath (Join-Path $GhDir 'Config.yaml') -Value @'
Type: PackageTask
WinGetIdentifier: Example.GitHubApp
StateFormat: 2
Ice:
  Handler: GitHubReleaseBody
  Repository: example/github-app
  Locale: en-US
  Fields:
    - ReleaseNotes
  RetryRuns: 3
'@
    Set-Content -LiteralPath (Join-Path $CustomDir 'Config.yaml') -Value @'
Type: PackageTask
WinGetIdentifier: Example.CustomIce
StateFormat: 2
Ice:
  Fields:
    - ReleaseNotes
  RetryRuns: 3
'@
    Set-Content -LiteralPath (Join-Path $CustomDir 'Ice.ps1') -Value 'param($Target, $Lookup, $Fields, $Response) return @{ ReleaseNotes = "from custom" }'

    $FakeRelease = [pscustomobject]@{
      tag_name = 'v3.1.0'
      draft    = $false
      body     = "## Changes`n- Fixed **bug** 1"
    }
    $Res = & $Script:PreviewScript -Name 'Example.GitHubApp' -TasksRoot $TasksRoot -PackageVersion '3.1.0' -Response $FakeRelease -OfflineOnly -NoPluginImport
    $Res.OfflineOnly | Should -BeTrue
    $Res.Locales[0].Handler | Should -BeExactly 'GitHubReleaseBody'
    $Res.Locales[0].ReleaseNotesPreview | Should -Match 'Fixed bug 1'
    $Res.Locales[0].Error | Should -BeNullOrEmpty

    # Custom Ice.ps1 must be rejected under -OfflineOnly
    { & $Script:PreviewScript -Name 'Example.CustomIce' -TasksRoot $TasksRoot -PackageVersion '1.0.0' -Response $FakeRelease -OfflineOnly -NoPluginImport } | Should -Throw '*OfflineOnly*'

    # GitHubReleaseBody without -Response must be rejected under -OfflineOnly
    { & $Script:PreviewScript -Name 'Example.GitHubApp' -TasksRoot $TasksRoot -PackageVersion '3.1.0' -OfflineOnly -NoPluginImport } | Should -Throw '*requires a supplied -Response*'
  }

  It 'supports TaskDependency handlers and enforces strict -Name validation' {
    $TasksRoot = Join-Path $TestDrive 'tasks-dep'
    $ProvDir = Join-Path $TasksRoot '#SharedProvider'
    $ChildDir = Join-Path $TasksRoot 'Vendor.Child.App'
    $null = New-Item -Path $ProvDir, $ChildDir -ItemType Directory -Force

    Set-Content -LiteralPath (Join-Path $ProvDir 'Ice.ps1') -Value 'param($Target, $Lookup, $Fields, $Response) return @{ ReleaseNotes = "Shared notes for $($Target.PackageIdentifier)" }'
    Set-Content -LiteralPath (Join-Path $ChildDir 'Config.yaml') -Value @'
Type: PackageTask
WinGetIdentifier: Vendor.Child.App
DependsOn:
  - '#SharedProvider'
StateFormat: 2
Ice:
  Handler: TaskDependency
  ProviderTask: '#SharedProvider'
  Locale: en-US
  Fields:
    - ReleaseNotes
  RetryRuns: 2
'@

    $Res = & $Script:PreviewScript -Name 'Vendor.Child.App' -TasksRoot $TasksRoot -PackageVersion '1.2.3' -NoPluginImport
    $Res.Locales[0].Handler | Should -BeExactly 'TaskDependency'
    $Res.Locales[0].ReleaseNotesPreview | Should -BeExactly 'Shared notes for Vendor.Child.App'

    # Reject traversal, separators, exact dots, trailing dots
    foreach ($BadName in @('.', '..', '../escape', 'a/b', 'a\b', 'C:evil', 'Vendor.App.')) {
      { & $Script:PreviewScript -Name $BadName -TasksRoot $TasksRoot -NoPluginImport } | Should -Throw '*Invalid task name*'
    }
  }

  It 'enforces production Ice policy validation parity, discovers v2 Comparison.Version, and runs in a fresh subprocess without -NoPluginImport' {
    $TasksRoot = Join-Path $TestDrive 'tasks-v2-parity'
    $V2Dir = Join-Path $TasksRoot 'Vendor.V2App'
    $BadRetryDir = Join-Path $TasksRoot 'Vendor.BadRetry'
    $BadGhDir = Join-Path $TasksRoot 'Vendor.BadGitHub'
    $null = New-Item -Path $V2Dir, $BadRetryDir, $BadGhDir -ItemType Directory -Force

    Set-Content -LiteralPath (Join-Path $V2Dir 'Config.yaml') -Value @'
Type: PackageTask
WinGetIdentifier: Vendor.V2App
Ice:
  Locale: en-US
  Fields:
    - ReleaseNotes
  RetryRuns: 2
'@
    Set-Content -LiteralPath (Join-Path $V2Dir 'State.yaml') -Value @'
StateFormat: 2
SnapshotId: 1
Comparison:
  Version: '2.3.3'
'@
    Set-Content -LiteralPath (Join-Path $V2Dir 'Log_1.yaml') -Value @'
StateFormat: 2
SnapshotId: 1
State:
  Version: '2.3.3'
  RealVersion: '2.3.3.0'
'@
    # Newer Log_2.yaml wins over stale checkpoint State.yaml (e.g. WriteCheckpoint: false)
    Set-Content -LiteralPath (Join-Path $V2Dir 'Log_2.yaml') -Value @'
StateFormat: 2
SnapshotId: 2
State:
  Version: '2.3.4'
  RealVersion: '2.3.4.0'
'@
    Set-Content -LiteralPath (Join-Path $V2Dir 'Ice.ps1') -Value 'param($Target, $Lookup, $Fields, $Response) return @{ ReleaseNotes = "Notes for $($Target.SourceVersion) / $($Target.PackageVersion)" }'

    $BadGhLocDir = Join-Path $TasksRoot 'Vendor.BadGitHubLocale'
    $BadGhArrLocDir = Join-Path $TasksRoot 'Vendor.BadGitHubArrLocale'
    $null = New-Item -Path $BadGhLocDir, $BadGhArrLocDir -ItemType Directory -Force
    Set-Content -LiteralPath (Join-Path $BadRetryDir 'Config.yaml') -Value "Type: PackageTask`nIce:`n  Fields: [ReleaseNotes]`n  RetryRuns: -1`n"
    Set-Content -LiteralPath (Join-Path $BadGhDir 'Config.yaml') -Value "Type: PackageTask`nIce:`n  Handler: GitHubReleaseBody`n  Repository: example/app`n  Locale: en-US`n  Fields: [ReleaseNotes, ReleaseNotesUrl]`n  RetryRuns: 1`n"
    Set-Content -LiteralPath (Join-Path $BadGhLocDir 'Config.yaml') -Value "Type: PackageTask`nIce:`n  Handler: GitHubReleaseBody`n  Repository: example/app`n  Locales: [en-US]`n  Fields: [ReleaseNotes]`n  RetryRuns: 1`n"
    Set-Content -LiteralPath (Join-Path $BadGhArrLocDir 'Config.yaml') -Value "Type: PackageTask`nIce:`n  Handler: GitHubReleaseBody`n  Repository: example/app`n  Locale: [en-US, fr-FR]`n  Fields: [ReleaseNotes]`n  RetryRuns: 1`n"

    # Validation parity rejects invalid policies (including non-scalar GitHubReleaseBody Locale) and unconfigured -Fields
    { & $Script:PreviewScript -Name 'Vendor.BadRetry' -TasksRoot $TasksRoot -NoPluginImport } | Should -Throw '*RetryRuns*'
    { & $Script:PreviewScript -Name 'Vendor.BadGitHub' -TasksRoot $TasksRoot -NoPluginImport } | Should -Throw '*GitHubReleaseBody*'
    { & $Script:PreviewScript -Name 'Vendor.BadGitHubLocale' -TasksRoot $TasksRoot -NoPluginImport } | Should -Throw '*GitHubReleaseBody*'
    { & $Script:PreviewScript -Name 'Vendor.BadGitHubArrLocale' -TasksRoot $TasksRoot -NoPluginImport } | Should -Throw '*GitHubReleaseBody*'
    { & $Script:PreviewScript -Name 'Vendor.V2App' -TasksRoot $TasksRoot -Fields @('ReleaseNotesUrl') -NoPluginImport } | Should -Throw '*not configured in Ice.Fields*'

    # Fresh subprocess startup WITHOUT -NoPluginImport discovers v2 Comparison.Version/RealVersion cleanly under StrictMode!
    $PwshExe = Join-Path $PSHOME ($IsWindows ? 'pwsh.exe' : 'pwsh')
    $RawOut = & $PwshExe -NoProfile -NonInteractive -File $Script:PreviewScript -Name 'Vendor.V2App' -TasksRoot $TasksRoot -AsJson 2>&1
    $LASTEXITCODE | Should -Be 0 -Because ($RawOut -join "`n")
    $Parsed = ($RawOut -join "`n") | ConvertFrom-Json
    $Parsed.SourceVersion | Should -BeExactly '2.3.4'
    $Parsed.PackageVersion | Should -BeExactly '2.3.4.0'
    $Parsed.Locales[0].ReleaseNotesPreview | Should -BeExactly 'Notes for 2.3.4 / 2.3.4.0'

    # Newer numeric head omitting RealVersion is authoritative as a unit (does NOT inherit stale RealVersion from State.yaml or Log_2.yaml)
    Set-Content -LiteralPath (Join-Path $V2Dir 'State.yaml') -Value "StateFormat: 2`nSnapshotId: 2`nComparison:`n  Version: '2.3.4'`n  RealVersion: '2.3.4.99'`n"
    Set-Content -LiteralPath (Join-Path $V2Dir 'Log_3.yaml') -Value "StateFormat: 2`nSnapshotId: 3`nState:`n  Version: '2.4.0'`n"
    $NoReal = & $Script:PreviewScript -Name 'Vendor.V2App' -TasksRoot $TasksRoot -NoPluginImport
    $NoReal.SourceVersion | Should -BeExactly '2.4.0'
    $NoReal.PackageVersion | Should -BeExactly '2.4.0'

    # Unwrapped numeric log and orphan State.yaml are rejected just like the v2 runner
    $UnwrappedDir = Join-Path $TasksRoot 'Vendor.Unwrapped'
    $OrphanDir = Join-Path $TasksRoot 'Vendor.OrphanCheckpoint'
    $null = New-Item -Path $UnwrappedDir, $OrphanDir -ItemType Directory -Force
    Set-Content -LiteralPath (Join-Path $UnwrappedDir 'Config.yaml') -Value "Type: PackageTask`nWinGetIdentifier: Vendor.Unwrapped`nIce:`n  Locale: en-US`n  Fields: [ReleaseNotes]`n  RetryRuns: 1`n"
    Set-Content -LiteralPath (Join-Path $UnwrappedDir 'Log_1.yaml') -Value "Version: '1.0.0'`n"
    Set-Content -LiteralPath (Join-Path $OrphanDir 'Config.yaml') -Value "Type: PackageTask`nWinGetIdentifier: Vendor.OrphanCheckpoint`nIce:`n  Locale: en-US`n  Fields: [ReleaseNotes]`n  RetryRuns: 1`n"
    Set-Content -LiteralPath (Join-Path $OrphanDir 'State.yaml') -Value "Version: '1.0.0'`n"
    { & $Script:PreviewScript -Name 'Vendor.Unwrapped' -TasksRoot $TasksRoot -NoPluginImport } | Should -Throw '*Invalid v2 task snapshot*'
    { & $Script:PreviewScript -Name 'Vendor.OrphanCheckpoint' -TasksRoot $TasksRoot -NoPluginImport } | Should -Throw '*has no numeric release snapshots*'
  }
}
