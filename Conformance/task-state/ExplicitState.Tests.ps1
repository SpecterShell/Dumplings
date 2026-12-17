#Requires -Version 7.6

Describe 'Detached state projection (existing rendering and manifest engines)' -Tag 'Unit', 'Offline' {
  BeforeAll {
    $root = Split-Path (Split-Path $PSScriptRoot)
    . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package
  }

  It 'projects <id> without publishing or modifying caller state' -ForEach (Get-Content -LiteralPath (Join-Path $PSScriptRoot 'explicit-state.v1.json') -Raw | ConvertFrom-Json -AsHashtable).cases {
    $spec = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'explicit-state.v1.json') -Raw | ConvertFrom-Json -AsHashtable
    $spec.contractVersion | Should -Be 1
    $before = ConvertTo-Json $spec -Depth 20 -Compress
    $state = if ($currentStateArgument -eq 'omitted') { $spec.contextState } else { $spec[$currentStateArgument] }

    # The message command will enqueue this detached text. No queue, token or network is needed to verify it.
    $view = @{ Config = $spec.config; CurrentState = $state; Logs = @() }
    $message = ConvertTo-PackageTaskMessage -Task $view -Format Telegram
    foreach ($literal in $messageContains) { $message.Contains($literal) | Should -BeTrue -Because "the message must contain '$literal'" }
    foreach ($literal in $messageExcludes) { $message.Contains($literal) | Should -BeFalse -Because "the message must exclude '$literal'" }

    # Replay the local projection used by submission. CachedOnly with supplied hashes avoids fetching installer bytes.
    Mock Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate { throw 'Unexpected download during offline replay.' }
    Mock Get-WebResponseHeader -ModuleName WinGetManifestUpdate { throw 'Unexpected release date lookup during offline replay.' }
    $model = ConvertFrom-WinGetMergedManifest -Manifest $spec.referenceManifest
    $version = $state.Contains('RealVersion') ? $state.RealVersion : $state.Version
    $result = Update-WinGetManifest -Manifest $model -PackageVersion $version -InstallerEntries $state.Installer -LocaleEntries $state.Locale -InstallerAcquisitionPolicy CachedOnly -SkipInstallerAnalysis -Logger { $null = $args }
    $result.PackageVersion | Should -BeExactly $packageVersionExpected
    $result.Installers.Count | Should -Be 1
    $result.Installers[0].InstallerUrl | Should -BeExactly $installerUrlExpected
    $result.Installers[0].InstallerSha256 | Should -BeExactly $state.Installer[0].InstallerSha256
    $result.DefaultLocalization.ReleaseNotes | Should -BeExactly $notesExpected
    Should -Invoke Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate -Exactly -Times 0
    Should -Invoke Get-WebResponseHeader -ModuleName WinGetManifestUpdate -Exactly -Times 0
    (ConvertTo-Json $spec -Depth 20 -Compress) | Should -BeExactly $before
  }
}
