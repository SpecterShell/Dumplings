#Requires -Version 7.6
param([string]$EvidencePath)

Describe 'Direct checksum task replay: <id>' -Tag Offline -ForEach @(
  @{ id = 'Adobe.CreativeCloud' }
  @{ id = 'Huya.Huya' }
  @{ id = 'Polyv.PolyvLiveCommunity' }
  @{ id = 'Xink.XinkClientAD' }
) {
  BeforeAll {
    $root = (Resolve-Path "$PSScriptRoot/../../..").Path
    . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package
    . "$PSScriptRoot/../ReplayContext.ps1"
    . "$PSScriptRoot/../tracked-batches/Sources.ps1"
    # Mock the real cmdlet signatures, not the older replay's URL-only stubs.
    Remove-Item Function:\Invoke-WebRequest, Function:\Invoke-RestMethod
    function global:Write-Log { param([Parameter(ValueFromPipeline)]$Object, $Level) process {} }
    function Show-Markdown { param([Parameter(ValueFromPipeline)]$InputObject) process {} }
    function Read-ProductVersionFromExe($Path) { $version }
    function Read-ProductVersionFromMsi { param([Parameter(ValueFromPipeline)]$Path) process { $version } }
    $prefix = "Tasks/$id"
    $legacy = (git -C $root show "f6d05d024dc6446f53b4461a1479392d2a0d3d32:${prefix}/Script.ps1") -join "`n"
    if ($LASTEXITCODE) { throw "Missing frozen script: $prefix" }
    $current = Get-Content -LiteralPath "$root/$prefix/Script.ps1" -Raw
    $config = Get-Content -LiteralPath "$root/$prefix/Config.yaml" -Raw | ConvertFrom-Yaml -Ordered
    $latestLog = Get-ChildItem -LiteralPath "$root/$prefix" -Filter 'Log_*.yaml' -File |
      Where-Object { $_.BaseName -match '^Log_\d+$' } |
      Sort-Object { [long]($_.BaseName.Substring(4)) } |
      Select-Object -Last 1
    if (-not $latestLog) { throw "Missing numeric v2 snapshot in $root/$prefix" }
    $prior = (Get-Content -LiteralPath $latestLog.FullName -Raw | ConvertFrom-Yaml -Ordered).State
    $url = $prior.Installer[0].InstallerUrl
    New-ReplayPayload "$TestDrive/original"
    New-ReplayPayload "$TestDrive/rebuilt" -Rebuilt
    $originalHash = (Get-FileHash "$TestDrive/original").Hash
    $prior.Installer[0].InstallerSha256 = $originalHash
    $priorChecksum = if ($prior.Contains('Hash') -and $prior.Hash) {
      [string]$prior.Hash
    } elseif ($prior.InstallerTracking -and $prior.InstallerTracking.Artifacts) {
      $art = @($prior.InstallerTracking.Artifacts.Values)[0]
      if ($art.AcceptedValues -and $art.AcceptedValues.Count -gt 0) { [string]$art.AcceptedValues[0] } else { $originalHash }
    } else {
      $originalHash
    }
    if ($prior.InstallerTracking -and $prior.InstallerTracking.Artifacts) {
      foreach ($art in $prior.InstallerTracking.Artifacts.Values) {
        $art.Sha256 = $originalHash
        $art.RequestIdentity = ''
      }
    }
    $legacyPrior = Copy-Object $prior
    $legacyPrior.Remove('InstallerTracking')
    $legacyPrior.Remove('InstallerSignatures')
    $legacyPrior['Hash'] = $priorChecksum
    $reference = "$TestDrive/reference"
    New-WinGetManifestModel -PackageIdentifier $id -PackageVersion '1.0' -ManifestVersion '1.12.0' -InstallerDefaults @{} -Installers @(
      @{ Architecture = 'x64'; InstallerType = 'nullsoft'; InstallerUrl = $url; InstallerSha256 = 'A' * 64 }
    ) -DefaultLocalization @{ PackageLocale = 'en-US'; Publisher = 'Offline'; PackageName = $id; License = 'MIT'; ShortDescription = 'Offline comparison' } |
      ConvertTo-WinGetManifestYaml | Add-WinGetLocalManifests -PackageIdentifier $id -PackageVersion '1.0' -RootPath "$reference/manifests"
    Mock Invoke-WebRequest {
      if ([string]$Uri -like 'https://prod-rel-ffc-ccm.oobesaas.adobe.com/*') {
        [string]$Uri | Should -BeExactly "$url&t=$(Get-Date -Format yyyyMMdd)"
        $PesterBoundParameters.Method | Should -Be 'GET'
        [IO.File]::Copy($payload, $PesterBoundParameters.OutFile, $true)
        return
      }
      if ([string]$Uri -eq $url -and $OutFile) { [IO.File]::Copy($payload, $OutFile, $true); return }
      if ([string]$Uri -ne $url) { throw "Unexpected request: $Uri" }
      @{ Headers = @{ 'x-oss-hash-crc64ecma' = @($checksum) } }
    }
    Mock Invoke-WebRequest -ModuleName FileSystem {
      if ($id -eq 'Adobe.CreativeCloud') { [string]$Uri | Should -BeExactly "$url&t=$(Get-Date -Format yyyyMMdd)" }
      [IO.File]::Copy($payload, $OutFile, $true)
    }
    Mock Invoke-RestMethod {
      [string]$Uri | Should -BeExactly 'https://cdn-ffc.oobesaas.adobe.com/core/v1/applications?name=CreativeCloud&platform=win64'
      @{ applications = @{ application = @(@{ name = 'CreativeCloud'; version = $version }) } }
    }
    Mock Invoke-HttpInstallerHeaderProbe -ModuleName InstallerTracking {
      $Method | Should -Be 'HEAD'
      $Uri | Should -Be $url
      @{ StatusCode = 200; Headers = @{ 'x-oss-hash-crc64ecma' = $checksum }; RequestUri = $url }
    }
    Mock Invoke-HttpInstallerDownload -ModuleName InstallerTracking {
      $Uri | Should -Be $url
      [IO.File]::Copy($payload, $DestinationPath, $true)
      @{ DestinationPath = $DestinationPath; FinalUri = $url; HttpStatusCode = 200; ResponseHeaders = "x-oss-hash-crc64ecma: $checksum" }
    }
    Mock Get-InstallerSignatureObservation -ModuleName InstallerSignature { @{ Presence = 'Unsigned'; VerificationStatus = 'NotSigned'; SignatureType = 'None' } }
    Mock Invoke-GitHubApi -ModuleName WinGetGitHubRepo { throw 'Expected local manifests' }
    Mock Invoke-WinGetInstallerDownload -ModuleName WinGetManifestUpdate { throw 'Expected retained installer file' }
    Mock Get-WebResponseHeader -ModuleName WinGetManifestUpdate { @{ Headers = @{ 'Last-Modified' = 'Thu, 15 Jan 2026 12:00:00 GMT' } } }
  }

  It 'compares <case> candidates and outgoing manifest values' -ForEach @(
    @{ case = 'FirstVerification'; changed = $false; publish = $false }
    @{ case = 'HeaderChurn'; changed = $false; publish = $false }
    @{ case = 'Rebuilt'; changed = $true; publish = $true }
    @{ case = 'Rollbacked'; changed = $true; publish = $true }
    @{ case = 'Updated'; changed = $true; publish = $true }
  ) {
    $version = switch ($case) { 'Rollbacked' { '0.1' }; 'Updated' { '999.1' }; default { $prior.Version } }
    $checksum = if ($case -eq 'FirstVerification') { $priorChecksum } else { '12345' }
    $apiVersionOnly = $id -eq 'Adobe.CreativeCloud' -and $case -eq 'Updated'
    $payload = if ($changed -and !$apiVersionOnly) { "$TestDrive/rebuilt" } else { "$TestDrive/original" }
    $records = [ordered]@{}
    foreach ($route in 'legacy', 'tracked') {
      $isLegacy = $route -eq 'legacy'
      $work = (New-Item "$TestDrive/runs/$id/$case/$route" -ItemType Directory -Force).FullName
      [IO.File]::WriteAllText("$work/Script.ps1", ($isLegacy ? $legacy : $current))
      if ($isLegacy) {
        $legacyPrior | ConvertTo-Yaml -OutFile "$work/State.yaml"
      } else {
        [ordered]@{ StateFormat = 2; State = $prior } | ConvertTo-Yaml -OutFile "$work/Log_1.yaml"
      }
      $Global:DumplingsCache = (New-Item "$work/cache" -ItemType Directory).FullName
      $Global:DumplingsOutput = (New-Item "$work/output" -ItemType Directory).FullName
      $Global:DumplingsPreference = @{ Force = $false; Dry = $true; EnableWrite = $true; EnableMessage = $false; EnableSubmit = $true; SkipInstallerAnalysis = $true; LocalRepoPath = $reference; WinGetOriginRepoOwner = 'offline' }
      $Global:DumplingsStorage = @{ __DumplingsWinGetSubmissionClaims = [Collections.Concurrent.ConcurrentDictionary[string, string]]::new() }
      if ($apiVersionOnly -and $route -eq 'tracked') {
        # Establish the old reader identity before changing only the API version.
        $version = $prior.Version
        $Global:DumplingsPreference.Dry = $false
        $Global:DumplingsPreference.EnableSubmit = $false
        $seed = New-ReplayPackageContext $id $work $config
        try {
          Invoke-ReplayPackageScript $seed
          $seed.Logs | Should -Contain 'Installer tracking: EvidenceChanged'
        } finally { Close-ReplayPackageContext $seed }
        $Global:DumplingsPreference.Dry = $true
        $Global:DumplingsPreference.EnableSubmit = $true
        $version = '999.1'
      }
      $task = New-ReplayPackageContext $id $work $config -Legacy:$isLegacy
      try {
        Invoke-ReplayPackageScript $task -Legacy:$isLegacy
        $outgoing = [ordered]@{}
        foreach ($file in Get-ChildItem "$work/output" -Recurse -File -Filter '*.yaml') {
          $outgoing[$file.Name] = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Yaml -Ordered
        }
        $persisted = Get-ReplayPersistedState -WorkDir $work -Legacy:$isLegacy
        $records[$route] = @{ Current = $task.CurrentState; Candidate = ($task.PendingTaskUpdate.CandidateState ?? $task.CurrentState); Persisted = $persisted; Outgoing = $outgoing }
        if ($route -eq 'tracked') {
          $task.Config.Contains('IgnorePRCheck') | Should -BeFalse
          $task.Logs | Should -Contain "Installer tracking: $(if ($publish) { $case } else { 'EvidenceChanged' })"
          $records[$route].Candidate.Installer[0].InstallerSha256 | Should -BeExactly (Get-FileHash $payload).Hash
          @($task.InstallerFiles.Values).Count | Should -Be 1
          ($outgoing.Count -gt 0) | Should -Be $publish
          if ($publish) { $outgoing["$id.installer.yaml"].Installers[0].InstallerUrl | Should -BeExactly $url }
          if (!$publish) {
            Test-ObjectValueEqual $records[$route].Candidate.Installer $prior.Installer | Should -BeTrue
            $records[$route].Candidate.Contains('Hash') | Should -BeFalse
          }
          # Dry mode must not write new snapshot files; persisted head remains the seeded snapshot.
          $expectedLogCount = if ($apiVersionOnly) { 2 } else { 1 }
          @(Get-ChildItem "$work" -File -Filter 'Log_*.yaml').Count | Should -Be $expectedLogCount
          $records[$route].Persisted.Version | Should -BeExactly $prior.Version
        }
      } finally { Close-ReplayPackageContext $task }
      if ($route -eq 'tracked' -or $id -ne 'Adobe.CreativeCloud') {
        @(Get-ChildItem $Global:DumplingsCache -Force).Count | Should -Be 0
      }
    }
    if ($EvidencePath) {
      $null = New-Item -ItemType Directory -Path $EvidencePath -Force
      $records | ConvertTo-Json -Depth 50 | Set-Content "$EvidencePath/$id.$case.json"
    }
    if ($publish) {
      foreach ($key in 'Version', 'Locale') {
        Test-ObjectValueEqual $records.legacy.Current[$key] $records.tracked.Current[$key] | Should -BeTrue -Because $key
      }
      $records.legacy.Current.Installer[0].InstallerUrl | Should -BeExactly $records.tracked.Current.Installer[0].InstallerUrl
      Test-ObjectValueEqual $records.legacy.Outgoing $records.tracked.Outgoing | Should -BeTrue
    }
    if ($case -eq 'HeaderChurn' -and $id -in 'Huya.Huya', 'Polyv.PolyvLiveCommunity') {
      $records.legacy.Outgoing.Count | Should -BeGreaterThan 0
    }
  }

  AfterAll { Remove-Item Function:\Write-Log -ErrorAction Ignore }
}
