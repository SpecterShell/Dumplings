#Requires -Version 7.6
param([ValidateSet('Direct', 'Discovery', 'Metadata', 'Prefetch')][string[]]$Batch = @('Direct', 'Discovery', 'Metadata', 'Prefetch'), [string]$EvidencePath)

BeforeDiscovery {
  $inventory = Import-PowerShellDataFile "$PSScriptRoot/Batches.psd1"
  $cases = foreach ($group in $Batch) { foreach ($id in $inventory[$group]) { @{ id = $id; group = $group } } }
}

Describe 'Tracked script migration' -Tag Offline {
  BeforeAll {
    $root = (Resolve-Path "$PSScriptRoot/../../..").Path
    $revision = (Import-PowerShellDataFile "$PSScriptRoot/Batches.psd1").Revision
    Import-Module "$root/Core/Libraries/Execution.psm1" -Global
    . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package
    . "$PSScriptRoot/../ReplayContext.ps1"
    function Get-FrozenText($path) {
      $lines = git -C $root show "${revision}:$path"
      if ($LASTEXITCODE) { throw "Missing frozen input: $path" }
      $lines -join "`n"
    }
    function Get-ComparableTrackingState($State) {
      $copy = Copy-Object $State
      # Reader identity hashes literal source, including changed indentation.
      foreach ($artifact in $copy.InstallerTracking.Artifacts.Values) { $null = $artifact.Remove('VersionReaderIdentity') }
      $copy
    }
    function global:Write-Log {
      param([Parameter(ValueFromPipeline)]$Object, $Level)
      process {
        if ($Object -like 'Writing current state to log file *') { $global:TrackedBatchEvents.Add('Write') }
        if ($Object -ceq 'Submitting WinGet manifests') { $global:TrackedBatchEvents.Add('Submit') }
        if ($Object -ceq 'Running in dry mode. Exiting...') { $global:TrackedBatchEvents.Add('DryReturn') }
      }
    }
    function global:Show-Markdown {
      param([Parameter(ValueFromPipeline)]$InputObject)
      process { $global:TrackedBatchEvents.Add('Print'); $global:TrackedBatchPrinted.Add($InputObject) }
    }
    . "$PSScriptRoot/Sources.ps1"
    function Read-ProductVersionFromExe($Path) { '2026.1.2.3' }
    function Read-ProductVersionFromMsi($Path) { '2026.1.2.3' }
    function Read-ProductVersionFromNSIS($Path) { '2026.1.2.3' }
    function Read-ProductVersionFromInstallBuilder($Path) { '2026.1.2.3' }
    function Read-FileVersionFromExe { param([Parameter(ValueFromPipeline)]$Path) process { '2026.1.2.3' } }
    function Read-ProductVersionRawFromExe($Path) { [version]'2026.1.2.3' }
    function Get-AdvancedInstallerMsiInfo($Path, $Architecture) { @{ DisplayVersion = '2026.1.2.3' } }
    function Get-InnoInfo($Path) { @{ AppVersion = '2026.1.2.3' } }
  }

  It '<group>/<id> matches the historical script across accepted tracking decisions' -ForEach $cases {
    $dir = (New-Item "$TestDrive/$id" -ItemType Directory).FullName
    $prefix = "Tasks/$id"
    $log = Get-FrozenText "$prefix/State.yaml"
    $prior = Get-FrozenText "$prefix/$log" | ConvertFrom-Yaml -Ordered
    $config = Get-FrozenText "$prefix/Config.yaml" | ConvertFrom-Yaml -Ordered
    $liveConfig = Get-Content -LiteralPath "$root/$prefix/Config.yaml" -Raw | ConvertFrom-Yaml -Ordered
    $urls = @($prior.Installer.InstallerUrl)
    $legacy = Get-FrozenText "$prefix/Script.ps1"
    $live = [IO.File]::ReadAllText("$root/$prefix/Script.ps1")
    $legacy | Should -Match '\$this\.CheckInstallerUpdates\('
    $live | Should -Match 'Get-DumplingsTaskUpdate'
    # The reader's literal source is its cache identity, including line endings.
    $legacy = $legacy.ReplaceLineEndings(($live.Contains("`r`n") ? "`r`n" : "`n"))
    $reference = Join-Path $dir 'reference'
    $locales = @('en-US', 'zh-CN', 'de-AT', 'en-GB')
    $installers = @(foreach ($entry in $prior.Installer) {
        $i = [ordered]@{ Architecture = $entry.Architecture ?? 'x64'; InstallerType = $entry.InstallerType ?? 'nullsoft'; InstallerUrl = $entry.InstallerUrl; InstallerSha256 = 'A' * 64 }
        if ($i.InstallerType -eq 'zip' -or $entry.NestedInstallerFiles) {
          $i.InstallerType = 'zip'; $i.NestedInstallerType = $entry.NestedInstallerType ?? 'msi'
          $i.NestedInstallerFiles = $entry.NestedInstallerFiles ?? @(@{ RelativeFilePath = 'setup.exe' })
        }
        $i
      })
    $model = New-WinGetManifestModel -PackageIdentifier $id -PackageVersion '1.0' -ManifestVersion '1.12.0' -InstallerDefaults @{} -Installers $installers -DefaultLocalization @{
      PackageLocale = 'en-US'; Publisher = 'Offline'; PackageName = $id; License = 'MIT'; ShortDescription = 'Offline comparison'
    } -Localizations @($locales[1..3] | ForEach-Object { @{ PackageLocale = $_; ShortDescription = 'Offline comparison' } })
    $model | ConvertTo-WinGetManifestYaml | Add-WinGetLocalManifests -PackageIdentifier $id -PackageVersion '1.0' -RootPath "$reference/manifests"
    New-ReplayPayload "$dir/original"
    New-ReplayPayload "$dir/rebuild" -Rebuilt
    Mock Invoke-HttpInstallerHeaderProbe -ModuleName InstallerTracking {
      $events.Add("Probe:$Method $Uri")
      @{ StatusCode = 200; Headers = $headers; RequestUri = [string]$Uri }
    }
    Mock Invoke-HttpInstallerDownload -ModuleName InstallerTracking {
      $events.Add("Download:$Uri")
      [IO.File]::Copy($payload, $DestinationPath, $true)
      @{ DestinationPath = $DestinationPath; FinalUri = [string]$Uri; HttpStatusCode = 200; ResponseHeaders = ($headers.GetEnumerator().ForEach({ "$($_.Key): $($_.Value)" }) -join "`r`n") }
    }
    Mock Invoke-WebRequest -ModuleName FileSystem {
      if ($group -ne 'Prefetch' -or !$OutFile) { throw "Unexpected file request: $Uri" }
      $events.Add("Prefetch:$Uri")
      [IO.File]::Copy($payload, $OutFile, $true)
      $global:TrackedPrefetchedPath = $OutFile
    }
    Mock Get-InstallerSignatureObservation -ModuleName InstallerSignature { [ordered]@{ ObservedAt = '2026-01-15T12:00:00Z'; Presence = 'Unsigned'; VerificationStatus = 'NotSigned'; SignatureType = 'None' } }
    Mock Invoke-GitHubApi -ModuleName WinGetGitHubRepo { throw 'Expected local manifest source' }
    Mock Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate { throw 'Expected retained installer file' }
    Mock Get-WebResponseHeader -ModuleName WinGetManifestUpdate { @{ Headers = @{ 'Last-Modified' = $headers['Last-Modified'] } } }
    Mock Send-QueuedTelegramMessage -ModuleName TaskEffects {
      $events.Add('Queue'); $messages.Add(@{ Text = $Message; Key = $QueueKey; Session = $SessionKey; Markdown = [bool]$AsMarkdown })
      @{ State = 'Queued' }
    }
    Mock Invoke-WebRequest -ModuleName TaskIce {
      if ($Uri -like '*VersionHistory.txt') {
        return @{ RawContentStream = [IO.MemoryStream]::new([Text.Encoding]::UTF8.GetBytes("VERSION HISTORY FOR CJWDEV ACCOUNT RESET TOOL`n`nVersion 2026.1.2.3`nOffline fix`nVersion 1.0")) }
      }
      throw "Unexpected Ice web request: $Uri"
    }
    $compare = @{}
    foreach ($route in 'legacy', 'command') {
      $isLegacy = $route -eq 'legacy'
      $readerIdentities = @{}
      foreach ($expected in 'New', 'Updated', 'Forced', 'Unchanged', 'EvidenceChanged', 'Rebuilt') {
        if ($expected -eq 'EvidenceChanged') {
          $baseline = $savedState
          # Neither a SHA256 nor an honest byte count can change when we serve these same bytes.
          if (!@($baseline.InstallerTracking.Artifacts.Values.Where({ $_.ValidatorKind -notin 'Hash', 'ContentLength' })).Count) { continue }
        }
        $work = (New-Item "$dir/$route/$expected" -ItemType Directory -Force).FullName
        [IO.File]::WriteAllText("$work/Script.ps1", ($route -eq 'legacy' ? $legacy : $live))
        if (-not $isLegacy -and (Test-Path -LiteralPath "$root/$prefix/Ice.ps1")) {
          Copy-Item -LiteralPath "$root/$prefix/Ice.ps1" -Destination "$work/Ice.ps1"
          if ($id -like 'Cjwdev.*' -and (Test-Path -LiteralPath "$root/Tasks/Cjwdev.Changelog")) {
            Copy-Item -LiteralPath "$root/Tasks/Cjwdev.Changelog" -Destination (Join-Path (Split-Path $work -Parent) 'Cjwdev.Changelog') -Recurse -Force
          }
        }
        $seededLogs = 0
        switch ($expected) {
          'Updated' {
            $lower = Copy-Object $prior
            $lower.Version = '0.0.1'
            if ($isLegacy) { $lower | ConvertTo-Yaml -OutFile "$work/State.yaml" }
            else { [ordered]@{ StateFormat = 2; State = $lower } | ConvertTo-Yaml -OutFile "$work/Log_1.yaml"; $seededLogs = 1 }
          }
          'Forced' {
            if ($isLegacy) { $prior | ConvertTo-Yaml -OutFile "$work/State.yaml" }
            else { [ordered]@{ StateFormat = 2; State = $prior } | ConvertTo-Yaml -OutFile "$work/Log_1.yaml"; $seededLogs = 1 }
          }
          { $_ -in 'Unchanged', 'EvidenceChanged', 'Rebuilt' } {
            if ($isLegacy) { $savedState | ConvertTo-Yaml -OutFile "$work/State.yaml" }
            else { [ordered]@{ StateFormat = 2; State = $savedState } | ConvertTo-Yaml -OutFile "$work/Log_1.yaml"; $seededLogs = 1 }
          }
        }
        $rebuilt = $expected -eq 'Rebuilt'
        $force = $expected -eq 'Forced'
        $publish = $expected -in 'Forced', 'Updated', 'Rebuilt'
        $write = $expected -ne 'Unchanged'
        $payload = $rebuilt ? "$dir/rebuild" : "$dir/original"
        $tag = $rebuilt ? 'rebuilt' : ($expected -eq 'EvidenceChanged' ? 'refreshed' : 'sample')
        $modified = switch ($tag) { 'rebuilt' { 'Sat, 17 Jan' } 'refreshed' { 'Fri, 16 Jan' } default { 'Thu, 15 Jan' } }
        $headers = [ordered]@{ ETag = $tag; 'Last-Modified' = "$modified 2026 12:00:00 GMT"; 'Content-Length' = [string](Get-Item $payload).Length; 'Content-MD5' = $tag; 'x-goog-hash' = "md5=$tag" }
        $Global:DumplingsCache = (New-Item "$work/cache" -ItemType Directory).FullName
        $Global:DumplingsOutput = (New-Item "$work/output" -ItemType Directory).FullName
        $Global:DumplingsPreference = @{ Force = $force; Dry = $true; EnableWrite = $true; EnableMessage = $true; EnableSubmit = $true; SkipInstallerAnalysis = $true; LocalRepoPath = $reference; WinGetOriginRepoOwner = 'offline' }
        $Global:DumplingsStorage = @{ __DumplingsWinGetSubmissionClaims = [Collections.Concurrent.ConcurrentDictionary[string, string]]::new() }
        Initialize-ReplaySources
        $global:TrackedBatchEvents = $events = [Collections.Generic.List[string]]::new()
        $global:TrackedBatchPrinted = $printed = [Collections.Generic.List[string]]::new()
        $messages = [Collections.Generic.List[object]]::new()
        $task = New-ReplayPackageContext $id $work ($isLegacy ? $config : $liveConfig) -Legacy:$isLegacy
        try {
          Invoke-ReplayPackageScript $task -Legacy:$isLegacy
          $task.Logs | Should -Contain "Installer tracking: $expected"
          $printed.Count | Should -Be ([int]($write -and $expected -ne 'EvidenceChanged'))
          ($messages.Count -gt 0) | Should -Be $publish
          if ($group -eq 'Metadata') { ($task.CurrentState.Locale.Value -join ' ') | Should -Match 'Offline fix' }
          $hashes = @{}
          foreach ($f in Get-ChildItem "$work/output" -Recurse -File -Filter '*.yaml') { $hashes[[IO.Path]::GetRelativePath("$work/output", $f.FullName)] = (Get-FileHash $f.FullName).Hash }
          ($hashes.Count -gt 0) | Should -Be $publish
          @(Get-ChildItem $work -File -Filter 'Log_*.yaml').Count | Should -Be $seededLogs
          $savedState = Copy-Object $task.CurrentState
          $persisted = Get-ReplayPersistedState -WorkDir $work -Legacy:$isLegacy
          $record = [ordered]@{ State = $task.CurrentState; Candidate = ($task.PendingTaskUpdate.CandidateState ?? $task.CurrentState); Status = $task.Status; Logs = $task.Logs; Printed = $printed; Events = $events; Messages = $messages; Manifests = $hashes; Persisted = $persisted }
          foreach ($key in $record.State.InstallerTracking.Artifacts.Keys) {
            $identity = $record.State.InstallerTracking.Artifacts[$key].VersionReaderIdentity
            $identity | Should -MatchExactly '^[A-F0-9]{64}$'
            if ($expected -eq 'New') { $readerIdentities[$key] = $identity }
            $identity | Should -BeExactly $readerIdentities[$key]
          }
          foreach ($path in $task.InstallerFiles.Values) { Test-Path -LiteralPath $path | Should -BeTrue }
          if ($EvidencePath) {
            $out = New-Item "$EvidencePath/$id/$route" -ItemType Directory -Force
            $record | ConvertTo-Json -Depth 80 | Set-Content "$($out.FullName)/$expected.json"
          }
          if ($route -eq 'legacy') { $compare[$expected] = $record }
          elseif ($id -eq 'wesmar.WSA-Next') {
            # Live wesmar.WSA-Next intentionally added an arm64 MSI after the frozen single-arch Revision.
            $record.State.Version | Should -BeExactly $compare[$expected].State.Version
            @($record.State.Installer).Count | Should -Be 2
            (@($record.State.Installer.Architecture) -join '|') | Should -BeExactly 'x64|arm64'
            Test-ObjectValueEqual $compare[$expected].State.Locale $record.State.Locale | Should -BeTrue
          }
          elseif ($id -eq 'Cjwdev.ADAccountResetTool') {
            # Live Cjwdev.ADAccountResetTool adopted Ice (covered by ice-cjwdev); verify tracking state & version parity.
            $record.State.Version | Should -BeExactly $compare[$expected].State.Version
            Test-ObjectValueEqual $compare[$expected].Status $record.Status | Should -BeTrue
            Test-ObjectValueEqual $compare[$expected].State.Locale $record.State.Locale | Should -BeTrue
          }
          else {
            foreach ($key in $record.Keys) {
              $before = $compare[$expected][$key]
              $after = $record[$key]
              if ($key -in 'State', 'Candidate', 'Persisted' -and $null -ne $before -and $null -ne $after) {
                $before = Get-ComparableTrackingState $before
                $after = Get-ComparableTrackingState $after
              }
              Test-ObjectValueEqual $before $after | Should -BeTrue -Because "$expected/$key must match the frozen script"
            }
          }
        } finally { Close-ReplayPackageContext $task }
        $legacyPrefetch = $group -eq 'Prefetch' -and $route -eq 'legacy'
        if ($group -eq 'Prefetch') { Test-Path -LiteralPath $global:TrackedPrefetchedPath | Should -Be $legacyPrefetch }
        @(Get-ChildItem $Global:DumplingsCache -Force).Count | Should -Be ([int]$legacyPrefetch)
      }
    }
  }
  AfterAll {
    Remove-Item Function:\Write-Log, Function:\Show-Markdown -ErrorAction Ignore
    Remove-Variable TrackedBatchEvents, TrackedBatchPrinted, TrackedPrefetchedPath -Scope Global -ErrorAction Ignore
  }
}
