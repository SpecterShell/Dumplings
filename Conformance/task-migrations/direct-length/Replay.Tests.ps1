#Requires -Version 7.6
param([string]$EvidencePath, [string]$OriginalsPath)

Describe 'Direct Content-Length migration' -Tag Offline {
  BeforeAll {
    $root = (Resolve-Path "$PSScriptRoot/../../..").Path
    $routes = if ($OriginalsPath) { 'before', 'after' } else { 'after' }
    if ($EvidencePath) { $null = New-Item -Path $EvidencePath -ItemType Directory -Force }
    . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package
    . "$PSScriptRoot/../ReplayContext.ps1"
    . "$PSScriptRoot/../tracked-batches/Sources.ps1"

    function Show-Markdown { param([Parameter(ValueFromPipeline)]$InputObject) process {} }
    function global:Write-Log {
      param([Parameter(ValueFromPipeline)]$Object, $Level)
      process {
        if ($Object -ceq 'Running in dry mode. Exiting...') { $global:DirectLengthDryReturns++ }
      }
    }
    function Invoke-WebRequest($Uri, $Method) {
      if ($Method -eq 'Head' -and $Uri -eq $url) {
        $requests.Add("Probe:$Method $Uri")
        return @{ Headers = @{ 'Content-Length' = @($length) } }
      }
      if ($Uri -like 'https://api.www.ing.be/*' -and $id -eq 'ING.Telelink') {
        return @{ Content = (@{ assets = @($url) } | ConvertTo-Json) }
      }
      if ($Uri -like 'https://worksheetcrafter.com/de/downloads/*' -and $id -like 'SchoolCraft.*') {
        return @{ Links = @(@{ href = $url; outerHTML = ('Download Windows / Download f' + [char]0xFC + 'r Windows') }) }
      }
      throw "Unexpected task request: $Method $Uri"
    }
    function Get-TempFile($Uri) {
      $requests.Add("Download:$Uri")
      $path = New-TempFile
      [IO.File]::Copy($payload, $path, $true)
      $path
    }
    function Read-ProductVersionFromExe {
      param([Parameter(ValueFromPipeline)]$Path)
      process { $reads.Add('EXE'); $version }
    }
    function Read-ProductVersionFromMsi {
      param([Parameter(ValueFromPipeline)]$Path)
      process {
        if ([IO.File]::ReadAllText($Path) -ne 'fixture') { throw 'Wrong archive member' }
        $reads.Add('MSI'); $version
      }
    }
  }

  It '<id> produces the expected release values and tracking decisions' -ForEach @(
    @{ id = 'ING.Telelink' }
    @{ id = 'SchoolCraft.WorksheetCrafter' }
    @{ id = 'SchoolCraft.WorksheetCrafter.Trial' }
  ) {
    $dir = (New-Item "$TestDrive/$id" -ItemType Directory).FullName
    $taskRoot = "$root/Tasks/$id"
    $config = Get-Content "$taskRoot/Config.yaml" -Raw | ConvertFrom-Yaml -Ordered
    if ($OriginalsPath) {
      $legacy = (Resolve-Path -LiteralPath "$OriginalsPath/$id/Script.ps1" -ErrorAction Stop).Path
    }
    $url = switch ($id) {
      'ING.Telelink' { 'https://assets.ing.com/m/30f385532b368088/original/Telelink6-Release.zip' }
      'SchoolCraft.WorksheetCrafter' { 'https://www.hidrive.strato.com/wget/7GAqjRGi' }
      'SchoolCraft.WorksheetCrafter.Trial' { 'https://www.hidrive.strato.com/wget/GrSTCOLm' }
    }
    $installer = [ordered]@{ Architecture = 'x64'; InstallerType = 'nullsoft'; InstallerUrl = $url; InstallerSha256 = 'A' * 64 }
    if ($id -eq 'ING.Telelink') {
      $installer.InstallerType = 'zip'
      $installer.NestedInstallerType = 'msi'
      $installer.NestedInstallerFiles = @(@{ RelativeFilePath = 'Telelink6.msi' })
    }
    $prior = @{ Installer = @($installer) }
    New-ReplayPayload "$dir/original"
    New-ReplayPayload "$dir/rebuild" -Rebuilt
    $reference = "$dir/reference"
    New-WinGetManifestModel -PackageIdentifier $id -PackageVersion '1.0' -ManifestVersion '1.12.0' -InstallerDefaults @{} -Installers @($installer) -DefaultLocalization @{
      PackageLocale = 'en-US'; Publisher = 'Offline'; PackageName = $id; License = 'MIT'; ShortDescription = 'Offline comparison'
    } | ConvertTo-WinGetManifestYaml | Add-WinGetLocalManifests -PackageIdentifier $id -PackageVersion '1.0' -RootPath "$reference/manifests"

    Mock Invoke-HttpInstallerHeaderProbe -ModuleName InstallerTracking {
      $requests.Add("Probe:$Method $Uri")
      @{ StatusCode = 200; Headers = @{ 'Content-Length' = $length }; RequestUri = [string]$Uri }
    }
    Mock Invoke-HttpInstallerDownload -ModuleName InstallerTracking {
      $requests.Add("Download:$Uri")
      [IO.File]::Copy($payload, $DestinationPath, $true)
      @{ DestinationPath = $DestinationPath; FinalUri = [string]$Uri; HttpStatusCode = 200; ResponseHeaders = "Content-Length: $length" }
    }
    Mock Get-InstallerSignatureObservation -ModuleName InstallerSignature {
      [ordered]@{ ObservedAt = '2026-01-15T12:00:00Z'; Presence = 'Unsigned'; VerificationStatus = 'NotSigned'; SignatureType = 'None' }
    }
    Mock Invoke-GitHubApi -ModuleName WinGetGitHubRepo { throw 'Expected local manifest source' }
    Mock Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate { throw 'Expected retained installer file' }
    Mock Get-WebResponseHeader -ModuleName WinGetManifestUpdate { @{ Headers = @{} } }
    Mock Send-QueuedTelegramMessage -ModuleName TaskEffects { $messages.Add($Message); @{ State = 'Queued' } }

    $records = [ordered]@{}
    foreach ($case in 'New', 'Updated', 'Rollbacked', 'Rebuilt', 'Forced', 'EvidenceChanged', 'Unchanged') {
      $records[$case] = [ordered]@{}
      $version = '2.0'
      $payload = "$dir/" + ($case -eq 'Rebuilt' ? 'rebuild' : 'original')
      $length = [string](Get-Item $payload).Length
      $oldLength = [string](Get-Item "$dir/original").Length
      $oldHash = (Get-FileHash "$dir/original").Hash
      if ($case -in 'Updated', 'Rollbacked') { $oldLength = '1'; $oldHash = 'A' * 64 }
      $oldVersion = switch ($case) { Updated { '1.0' }; Rollbacked { '3.0' }; default { $version } }
      $baseline = [ordered]@{ Version = $oldVersion; Installer = @([ordered]@{ InstallerUrl = $url; InstallerSha256 = $oldHash }); Locale = @(); ContentLength = $oldLength }
      $autoKey = 'auto:' + [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes('{}')))
      $srcDigest = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($url)))
      $v2Baseline = [ordered]@{
        Version           = $oldVersion
        Installer         = @([ordered]@{ InstallerUrl = $url; InstallerSha256 = $oldHash })
        Locale            = @()
        InstallerTracking = [ordered]@{
          SchemaVersion = 1
          Artifacts     = [ordered]@{
            $autoKey = [ordered]@{
              RequestIdentity       = ''
              SourceIdentity        = $srcDigest
              VersionReaderIdentity = ''
              ValidatorKind         = 'ContentLength'
              ValidatorName         = 'Content-Length'
              AcceptedValues        = @($oldLength)
              Sha256                = $oldHash
              Version               = $oldVersion
              RealVersion           = ''
            }
          }
        }
      }
      foreach ($route in $routes) {
        $isLegacy = $route -eq 'before'
        $work = (New-Item "$dir/$case/$route" -ItemType Directory -Force).FullName
        Copy-Item ($route -eq 'before' ? $legacy : "$taskRoot/Script.ps1") "$work/Script.ps1"
        if ($case -ne 'New') {
          if ($isLegacy) {
            $baseline | ConvertTo-Yaml -OutFile "$work/State.yaml"
          } elseif ($case -eq 'Unchanged') {
            [ordered]@{ StateFormat = 2; State = $trackedBaseline } | ConvertTo-Yaml -OutFile "$work/Log_1.yaml"
          } else {
            [ordered]@{ StateFormat = 2; State = $v2Baseline } | ConvertTo-Yaml -OutFile "$work/Log_1.yaml"
          }
        }
        $Global:DumplingsCache = (New-Item "$work/cache" -ItemType Directory).FullName
        $Global:DumplingsOutput = (New-Item "$work/output" -ItemType Directory).FullName
        $Global:DumplingsPreference = @{ Dry = $true; EnableWrite = $true; EnableMessage = $true; EnableSubmit = $true; SkipInstallerAnalysis = $true; LocalRepoPath = $reference; WinGetOriginRepoOwner = 'offline' }
        if ($case -eq 'Forced') { $Global:DumplingsPreference.Force = $true }
        $Global:DumplingsStorage = @{ __DumplingsWinGetSubmissionClaims = [Collections.Concurrent.ConcurrentDictionary[string, string]]::new() }
        $global:DirectLengthDryReturns = 0
        $requests = [Collections.Generic.List[string]]::new()
        $reads = [Collections.Generic.List[string]]::new()
        $messages = [Collections.Generic.List[string]]::new()
        $task = New-ReplayPackageContext $id $work $config -Legacy:$isLegacy
        try {
          Invoke-ReplayPackageScript $task -Legacy:$isLegacy
          $publish = $case -in 'Updated', 'Rollbacked', 'Rebuilt', 'Forced'
          ($messages.Count -gt 0) | Should -Be $publish
          $verify = $case -ne 'Unchanged' -and ($route -eq 'after' -or $case -ne 'EvidenceChanged')
          $reads.Count | Should -Be ([int]$verify)
          if ($verify) {
            $reads[0] | Should -Be ($id -eq 'ING.Telelink' ? 'MSI' : 'EXE')
            Test-Path -LiteralPath $task.InstallerFiles[$url] | Should -BeTrue
          }
          $requests.ToArray() -join '|' | Should -Be (@(
              if ($route -eq 'before' -or $case -notin 'New', 'Forced') { "Probe:Head $url" }
              if ($verify) { "Download:$url" }
            ) -join '|')
          # Dry mode must not write new snapshot logs to disk.
          $expectedLogs = if ($isLegacy -or $case -eq 'New') { 0 } else { 1 }
          @(Get-ChildItem $work -File -Filter 'Log_*.yaml').Count | Should -Be $expectedLogs
          if ($route -eq 'after') {
            $task.Config.IgnorePRCheck | Should -Not -BeTrue
            $task.PendingTaskUpdate.Outcome | Should -Be $case
            $task.PendingTaskUpdate.ShouldWrite | Should -Be $verify
            if ($case -eq 'EvidenceChanged') { $trackedBaseline = Copy-Object $task.CurrentState }
          } elseif ($case -eq 'Rebuilt') {
            $task.Config.IgnorePRCheck | Should -BeTrue
          }
          $manifests = @{}
          foreach ($file in Get-ChildItem "$work/output" -Recurse -File -Filter '*.yaml') {
            $manifests[[IO.Path]::GetRelativePath("$work/output", $file.FullName)] = (Get-FileHash $file.FullName).Hash
          }
          ($manifests.Count -gt 0) | Should -Be $publish
          $persisted = Get-ReplayPersistedState -WorkDir $work -Legacy:$isLegacy
          $records[$case][$route] = [ordered]@{
            Candidate     = $task.PendingTaskUpdate.CandidateState ?? $task.CurrentState
            Outgoing      = $task.CurrentState
            Persisted     = $persisted
            Manifests = $manifests; Requests = $requests.ToArray(); Messages = $messages.ToArray()
            IgnorePRCheck = [bool]$task.Config.IgnorePRCheck
          }
          if ($route -eq 'after') {
            $expectedHash = (Get-FileHash -LiteralPath $payload).Hash
            foreach ($state in $records[$case].after['Candidate', 'Outgoing']) {
              $state.Version | Should -BeExactly $version
              @($state.Installer).Count | Should -Be 1
              $state.Installer[0].InstallerUrl | Should -BeExactly $url
              $state.Installer[0].InstallerSha256 | Should -BeExactly $expectedHash
              $state.Contains('ContentLength') | Should -BeFalse
              $state.InstallerTracking.SchemaVersion | Should -Be 1
            }
            if ($case -eq 'New') {
              $records[$case].after.Persisted | Should -BeNullOrEmpty
            } else {
              $records[$case].after.Persisted.Version | Should -BeExactly $oldVersion
            }
          }
        } finally { Close-ReplayPackageContext $task }
        @(Get-ChildItem $Global:DumplingsCache -Force).Count | Should -Be 0
      }
      if (!$OriginalsPath) { continue }
      foreach ($side in 'Candidate', 'Outgoing', 'Persisted', 'Manifests') {
        if ($side -in 'Candidate', 'Outgoing' -and $case -in 'EvidenceChanged', 'Unchanged') { continue }
        if ($side -eq 'Persisted' -and $case -eq 'New') {
          $records[$case].before.Persisted | Should -BeNullOrEmpty
          $records[$case].after.Persisted | Should -BeNullOrEmpty
          continue
        }
        $left = Copy-Object $records[$case].before[$side]
        $right = Copy-Object $records[$case].after[$side]
        foreach ($key in 'ContentLength', 'InstallerTracking') { $left.Remove($key); $right.Remove($key) }
        if ($side -eq 'Candidate' -or $case -in 'EvidenceChanged', 'Unchanged') {
          $left.Remove('InstallerSignatures')
          $right.Remove('InstallerSignatures')
        }
        Test-ObjectValueEqual $left $right | Should -BeTrue -Because "$case/$side release values must match: $($left | ConvertTo-Json -Compress -Depth 20) vs $($right | ConvertTo-Json -Compress -Depth 20)"
      }
    }
    if ($EvidencePath) { $records | ConvertTo-Json -Depth 80 | Set-Content -LiteralPath "$EvidencePath/$id.json" }
  }

  AfterAll { Remove-Item Function:\Write-Log -ErrorAction Ignore }
}
