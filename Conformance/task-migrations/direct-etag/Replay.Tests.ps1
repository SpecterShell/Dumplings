#Requires -Version 7.6
param([string]$EvidencePath, [string]$BaselinePath, [string]$BulkPlan)

BeforeDiscovery {
  $cases = @(
    @{ Id = '3CX.MultilineTAPI' }
    @{ Id = 'BirdBrain.BlueBirdConnector' }
    @{ Id = 'Dalux.Dalux.MSI' }
    @{ Id = 'DATEV.SicherheitspaketCompact' }
    @{ Id = 'DATEV.SmartITConnect' }
    @{ Id = 'Zoho.Writer' }
    @{ Id = 'Workstreampeople.Anywhere365Integrator' }
    @{ Id = 'Pexip.ActivateEndpoint' }
    @{ Id = 'Philips.SpeechLive.MSI' }
    @{ Id = 'Softerra.AdaxesSelfServiceClient' }
    @{ Id = 'Wildix.WildixIntegrationService' }
    @{ Id = 'TandemHealth.Tandem.MSI' }
    @{ Id = 'TopoGrafix.EasyGPS' }
    @{ Id = 'Cjwdev.ADPermissionsReporter.Free' }
  )
  if ($BulkPlan) {
    $cases = Import-Csv -LiteralPath $BulkPlan | Where-Object Disposition -eq 'Migrated' | Group-Object Group | ForEach-Object {
      $entry = $_.Group[0]
      @{ Id = Split-Path (Split-Path $entry.File) -Leaf; Bulk = $entry }
    }
  }
}

Describe 'Direct ETag migration' -Tag Offline {
  BeforeAll {
    $root = (Resolve-Path "$PSScriptRoot/../../..").Path
    . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package
    . "$PSScriptRoot/../ReplayContext.ps1"
    . "$PSScriptRoot/../custom-single/Replay.ps1"
    Mock Invoke-HttpInstallerHeaderProbe -ModuleName InstallerTracking {
      $io.Add("HEAD:$Uri")
      $Method | Should -Be 'HEAD'
      @{ StatusCode = 200; Headers = @{ ETag = $etag }; RequestUri = [string]$Uri }
    }
    Mock Invoke-HttpInstallerDownload -ModuleName InstallerTracking {
      $io.Add("GET:$Uri")
      [IO.File]::Copy($payload, $DestinationPath, $true)
      @{ DestinationPath = $DestinationPath; FinalUri = [string]$Uri; HttpStatusCode = 200; ResponseHeaders = "ETag: $etag" }
    }
    Mock Get-InstallerSignatureObservation -ModuleName InstallerSignature { @{ Presence = 'Unsigned'; VerificationStatus = 'NotSigned'; SignatureType = 'None' } }
    function Read-ProductVersionFromMsi { param([Parameter(ValueFromPipeline)]$Path) process { $fixtureVersion } }
    function Read-ProductVersionFromExe { param([Parameter(ValueFromPipeline)]$Path) process { $fixtureProductVersion } }
    function Read-ProductVersionFromMSIX { param([Parameter(ValueFromPipeline)]$Path) process { $fixtureVersion } }
    function Read-ProductVersionFromNSIS { param([Parameter(ValueFromPipeline)]$Path) process { $fixtureVersion } }
    function Read-FileVersionFromExe { param([Parameter(ValueFromPipeline)]$Path) process { $fixtureVersion } }
    function Read-ProductVersionRawFromExe { param([Parameter(ValueFromPipeline)]$Path) process { [version]$fixtureVersion } }
    function Get-MsiInstallerInfo($Path) { @{ DisplayVersion = $fixtureVersion } }
    function Get-InstallShieldMsiInfo($Path, $Name) {
      $Name | Should -Be 'WiFi Sensor Software.msi'
      @{ DisplayVersion = $fixtureVersion }
    }
    function Get-WebResponseHeader($Uri, $Method, $UserAgent) {
      $Method | Should -Be 'GET'
      $UserAgent | Should -BeExactly $DumplingsBrowserUserAgent
      $io.Add("Probe GET:$Uri")
      @{ StatusCode = 200; Headers = @{ ETag = @($etag) }; RequestUri = [string]$Uri }
    }
    function Get-AdvancedInstallerMsiInfo($Path, $Architecture) {
      $Architecture | Should -Be 'x64'
      Test-Path -LiteralPath $Path | Should -BeTrue
      @{ DisplayVersion = $version }
    }
    function Invoke-WebRequest($Uri, $Method) {
      if ($Uri -eq 'https://cjwdev.com/Software/ADPermissionsReporter/Download.html') {
        return @{ Links = @(@{ href = 'https://cjwdev-pub.s3.amazonaws.com/AdPermissionsReporter/ADPermissionsReporter.zip' }) }
      }
      if ($Method -ne 'Head') { throw "Unexpected probe: $Method $Uri" }
      $io.Add("HEAD:$Uri")
      @{ Headers = @{ ETag = @($etag) } }
    }
    function Get-TempFile($Uri) {
      $io.Add("GET:$Uri")
      $path = Join-Path $Global:DumplingsCache ([guid]::NewGuid().ToString())
      [IO.File]::Copy($payload, $path)
      $path
    }
    function Invoke-RestMethod($Uri) {
      if ($Uri -ne 'https://cjwdev-pub.s3.amazonaws.com/AdPermissionsReporter/LatestVersion.xml') { throw "Unexpected source: $Uri" }
      @{ UpdateInformation = @{ VersionString = $version; NewFeatures = @{ NewFeature = @(@{ Version = $version; Details = 'Offline release notes' }) } } }
    }
    function New-BulkLifecycleScripts($Old, $New, $Plan) {
      $tokens = $errors = $null
      $oldAst = [Management.Automation.Language.Parser]::ParseInput($Old, [ref]$tokens, [ref]$errors)
      $errors.Count | Should -Be 0
      $newAst = [Management.Automation.Language.Parser]::ParseInput($New, [ref]$tokens, [ref]$errors)
      $errors.Count | Should -Be 0
      $top = @($oldAst.EndBlock.Statements)
      $tag = $top.Where({ $_.Extent.Text -match '^\$ETag\s*=' })[0]
      $probeIndex = [array]::IndexOf($top, $tag) - [int]($tag.Extent.Text -notmatch '^\$ETag\s*=\s*\(')
      $reader = $top.Where({ $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -eq 'Read-Installer' })[0].Extent.Text
      $head = '$this.CurrentState.Installer += [ordered]@{ InstallerUrl = ''https://fixture.invalid/setup'' }'
      $metadataFixture = if ($Plan.Enrichment) {
        @'
function METADATA {
  param([Collections.IDictionary]$CandidateState)
  $State = $CandidateState ?? $this.CurrentState
  $State.ReleaseTime = '2026-01-15'
  $State.Locale += [ordered]@{ Locale = 'en-US'; Key = 'ReleaseNotes'; Value = "Offline notes for $($State.Version)/$($State.RealVersion)" }
}
'@.Replace('METADATA', $Plan.Enrichment)
      } else { '' }
      $newDecision = $newAst.EndBlock.Statements.Where({ $_.Extent.Text -match '^\$DirectETagUpdate\s*=' })[0]
      @{
        Legacy   = [scriptblock]::Create(@($reader, $metadataFixture, $head, $Old.Substring($top[$probeIndex].Extent.StartOffset)) -join "`n")
        Tracking = [scriptblock]::Create((@('param($Context)', $metadataFixture, $head, $New.Substring($newDecision.Extent.StartOffset)) -join "`n").Replace('$this', '$Context'))
      }
    }
    function Get-ReleaseValues($state) {
      $copy = Copy-Object $state
      $null = $copy.Remove('ETag')
      $null = $copy.Remove('InstallerTracking')
      $null = $copy.Remove('InstallerSignatures')
      $copy
    }
  }

  It '<Id> preserves acceptance and submission inputs' -ForEach $cases {
    $dir = (New-Item "$TestDrive/$Id" -ItemType Directory).FullName
    Initialize-SingleReplay $dir
    $taskPath = "Tasks/$Id"
    $scriptFile = if ($Bulk) { $Bulk.File } else { "$Id/Script.ps1" }
    $base = 'f6d05d024dc6446f53b4461a1479392d2a0d3d32'
    $old = if ($BaselinePath) {
      $relative = $scriptFile
      $row = Import-Csv -LiteralPath "$BaselinePath/baseline.csv" | Where-Object File -CEQ $relative
      $originalScript = "$BaselinePath/originals/$relative"
      (Get-FileHash -LiteralPath $originalScript).Hash | Should -BeExactly $row.Before
      [IO.File]::ReadAllText($originalScript)
    } else {
      git -C $root show "${base}:$taskPath/Script.ps1"
      if ($LASTEXITCODE) { throw "Missing historical script: $taskPath" }
    }
    $DumplingsBrowserUserAgent = 'Offline Browser UA'
    if ($Bulk) {
      $staged = Join-Path (Split-Path $BulkPlan) "staged/$scriptFile"
      (Get-FileHash -LiteralPath $staged).Hash | Should -BeExactly $Bulk.After
      $scripts = New-BulkLifecycleScripts $old ([IO.File]::ReadAllText($staged)) $Bulk
    } else {
      $scripts = @{ Legacy = [scriptblock]::Create($old -join "`n"); Tracking = [scriptblock]::Create([IO.File]::ReadAllText("$root/$taskPath/Script.ps1")) }
    }
    $config = Get-Content -LiteralPath "$root/$taskPath/Config.yaml" -Raw | ConvertFrom-Yaml -Ordered
    $prior = if ($Bulk) {
      [ordered]@{
        Version   = ($Bulk.Reader -match '\.ToString\(3\)' ? '2026.1.2' : '2026.1.2.3')
        Installer = @([ordered]@{ InstallerUrl = 'https://fixture.invalid/setup' })
        Locale    = @([ordered]@{ Locale = 'en-US'; Key = 'ReleaseNotes'; Value = 'Previously accepted notes' })
      }
    } else {
      $latestLog = Get-ChildItem -LiteralPath "$root/$taskPath" -Filter 'Log_*.yaml' -File |
        Where-Object { $_.BaseName -match '^Log_\d+$' } |
        Sort-Object { [long]($_.BaseName.Substring(4)) } |
        Select-Object -Last 1
      if ($latestLog) { (Get-Content -LiteralPath $latestLog.FullName -Raw | ConvertFrom-Yaml -Ordered).State }
      else { Get-Content -LiteralPath "$root/$taskPath/State.yaml" -Raw | ConvertFrom-Yaml -Ordered }
    }
    if ($Bulk.Reader -match '; \$Version.Split') { $prior.RealVersion = '2026.1.2' }
    elseif ($Bulk.Reader -match '; .*Read-ProductVersionFromExe') { $prior.RealVersion = '2026.1.2.9' }
    $multi = !$Bulk -and $Id -eq 'Cjwdev.ADPermissionsReporter.Free'
    $original = "$dir/original"
    $changed = "$dir/changed"
    if ($multi) {
      $nested = (New-Item "$dir/nested" -ItemType Directory).FullName
      foreach ($file in $original, $changed) {
        [IO.File]::WriteAllText("$nested/ADPermissionsReporter.exe", $file)
        [IO.Compression.ZipFile]::CreateFromDirectory($nested, $file)
      }
    } else {
      [IO.File]::WriteAllText($original, 'prior bytes')
      [IO.File]::WriteAllText($changed, 'changed bytes')
    }
    $originalHash = (Get-FileHash -LiteralPath $original).Hash
    $prior.Installer | ForEach-Object { $_.InstallerSha256 = $originalHash }
    $prior.ETag = @('"original"')
    $trackedPrior = Copy-Object $prior
    $trackedPrior.Remove('ETag')
    $trackedPrior.Remove('InstallerSignatures')
    if (-not $trackedPrior.Contains('InstallerTracking') -or -not $trackedPrior.InstallerTracking) {
      $artifacts = [ordered]@{}
      foreach ($inst in @($trackedPrior.Installer)) {
        $sel = [ordered]@{}
        foreach ($sn in 'InstallerLocale', 'Architecture', 'InstallerType', 'NestedInstallerType', 'Scope') {
          if ($inst.Contains($sn)) { $sel[$sn] = $inst[$sn] }
        }
        $k = 'auto:' + [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes(($sel | ConvertTo-Json -Compress))))
        $artifacts[$k] = [ordered]@{
          RequestIdentity       = ''
          SourceIdentity        = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes([string]$inst.InstallerUrl)))
          VersionReaderIdentity = ''
          ValidatorKind         = 'ETag'
          ValidatorName         = 'ETag'
          AcceptedValues        = @('"original"')
          Sha256                = $originalHash
          Version               = [string]$trackedPrior.Version
          RealVersion           = [string]$trackedPrior['RealVersion']
        }
      }
      $trackedPrior['InstallerTracking'] = [ordered]@{ SchemaVersion = 1; Artifacts = $artifacts }
    } else {
      foreach ($art in $trackedPrior.InstallerTracking.Artifacts.Values) {
        $art.Sha256 = $originalHash
        $art.RequestIdentity = ''
        $art.VersionReaderIdentity = ''
        $art.AcceptedValues = @('"original"')
      }
    }
    $records = [ordered]@{}
    foreach ($case in 'Verify', 'Fast', 'Refresh', 'New', 'Updated', 'Rollback', 'Rebuilt', 'Forced') {
      $records[$case] = @{}
      foreach ($route in 'Legacy', 'Tracking') {
        $isLegacy = $route -eq 'Legacy'
        $global:CustomSingleEvents = [Collections.Generic.List[object]]::new()
        $io = [Collections.Generic.List[string]]::new()
        $work = (New-Item "$dir/$case/$route" -ItemType Directory -Force).FullName
        $Global:DumplingsCache = (New-Item "$work/cache" -ItemType Directory).FullName
        $Global:DumplingsPreference = @{ Dry = $false; EnableWrite = $true; EnableSubmit = $true; EnableMessage = [bool]$Bulk }
        if ($case -eq 'Forced') { $Global:DumplingsPreference.Force = $true }
        $Global:DumplingsStorage = @{ __DumplingsWinGetSubmissionClaims = [Collections.Concurrent.ConcurrentDictionary[string, string]]::new() }
        if ($case -ne 'New') {
          $state = if ($route -eq 'Tracking' -and $case -in 'Fast', 'Refresh') { $records.Verify.Tracking.State } elseif ($route -eq 'Tracking') { $trackedPrior } else { $prior }
          if ($isLegacy) {
            $state | ConvertTo-Yaml -OutFile "$work/State.yaml"
          } else {
            [ordered]@{ StateFormat = 2; State = $state } | ConvertTo-Yaml -OutFile "$work/Log_1.yaml"
          }
        }
        $version = switch ($case) { Updated { '9999.0' } Rollback { '0.0.1' } default { $prior.Version } }
        $fixtureVersion = if ($Bulk) {
          switch ($case) { Updated { '9999.0.0.4' } Rollback { '0.0.1.4' } default { '2026.1.2.3' } }
        } else { $version }
        $fixtureProductVersion = if ($Bulk.Reader -match '; .*Read-ProductVersionFromExe') { ([version]$fixtureVersion).ToString(3) + '.9' } else { $fixtureVersion }
        $payload = $case -in 'Verify', 'Fast', 'Refresh' ? $original : $changed
        $etag = if ($case -in 'Verify', 'Fast') { '"original"' } else { '"' + $case + '"' }
        Copy-Item -LiteralPath "$root/Tasks/$scriptFile" -Destination "$work/Script.ps1"
        if (-not $isLegacy -and (Test-Path -LiteralPath "$root/$taskPath/Ice.ps1")) {
          Copy-Item -LiteralPath "$root/$taskPath/Ice.ps1" -Destination "$work/Ice.ps1"
          if ($Id -like 'Cjwdev.*' -and (Test-Path -LiteralPath "$root/Tasks/Cjwdev.Changelog")) {
            Copy-Item -LiteralPath "$root/Tasks/Cjwdev.Changelog" -Destination (Join-Path (Split-Path $work -Parent) 'Cjwdev.Changelog') -Recurse -Force
          }
        }
        $task = New-ReplayPackageContext $Id $work $config -Legacy:$isLegacy
        if ($Id -eq 'Cjwdev.ADPermissionsReporter.Free') {
          Mock Invoke-RestMethod -ModuleName TaskIce {
            if ($Uri -ne 'https://cjwdev-pub.s3.amazonaws.com/AdPermissionsReporter/LatestVersion.xml') { throw "Unexpected Ice source: $Uri" }
            [xml]"<UpdateInformation><ProductName>AD Permissions Reporter</ProductName><VersionString>$version</VersionString><NewFeatures><NewFeature><Version>$version</Version><Details>Offline release notes</Details></NewFeature></NewFeatures></UpdateInformation>"
          }
        }
        $acceptedBefore = Copy-Object $task.LastState
        $global:CustomSingleTask = $task
        try {
          Invoke-ReplayPackageScript $task $scripts[$route] -Legacy:$isLegacy
          $outgoing = @($global:CustomSingleEvents.Where({ $_.Action -eq 'Submit' }))
          $outgoing.Count | Should -Be ([int]($case -in 'Updated', 'Rollback', 'Rebuilt', 'Forced'))
          $downloads = @($io -like 'GET:*').Count
          $downloads | Should -Be ([int]($case -notin 'Verify', 'Fast' -or ($case -eq 'Verify' -and $route -eq 'Tracking')))
          if ($Bulk.Group -like '*GET browser UA*') {
            @($io -like 'Probe GET:*').Count | Should -Be ([int]($route -eq 'Legacy' -or $case -notin 'New', 'Forced'))
          }
          $record = @{ State = Copy-Object $task.CurrentState; Outgoing = $outgoing; IO = $io.ToArray(); Written = [bool]$task.WrittenStatePath }
          if ($Bulk) {
            $record.Prints = @($global:CustomSingleEvents.Where({ $_.Action -eq 'Print' })).Count
            $record.Queues = @($global:CustomSingleEvents.Where({ $_.Action -eq 'Queue' })).Count
            ($record.Queues -gt 0) | Should -Be ($outgoing.Count -gt 0)
            $record.Prints | Should -Be ([int]($case -in 'New', 'Updated', 'Rollback', 'Rebuilt', 'Forced'))
            $record.Written | Should -Be ($case -notin 'Verify', 'Fast' -or ($route -eq 'Tracking' -and $case -eq 'Verify'))
          }
          if ($route -eq 'Tracking') {
            $expected = switch ($case) {
              Verify { 'EvidenceChanged' } Fast { 'Unchanged' } Refresh { 'EvidenceChanged' } Rollback { 'Rollbacked' } default { $case }
            }
            $task.PendingTaskUpdate.Outcome | Should -Be $expected
            $record.Candidate = Copy-Object $task.PendingTaskUpdate.CandidateState
            Test-ObjectValueEqual (Get-ReleaseValues $record.Candidate) (Get-ReleaseValues $record.State) | Should -BeTrue
          }
          $records[$case][$route] = $record
          if ($route -eq 'Tracking') {
            [bool]$task.Config.IgnorePRCheck | Should -BeFalse
            if ($case -in 'Verify', 'Fast', 'Refresh') {
              Test-ObjectValueEqual (Get-ReleaseValues $record.State) (Get-ReleaseValues $acceptedBefore) |
                Should -BeTrue -Because "$case must retain accepted release values; logs: $($task.Logs -join '; ')"
              $record.Written | Should -Be ($case -ne 'Fast')
              $record.State.InstallerTracking.Artifacts.Count | Should -Be $prior.Installer.Count
            } else {
              $legacy = $records[$case].Legacy
              Test-ObjectValueEqual (Get-ReleaseValues $legacy.State) (Get-ReleaseValues $record.State) | Should -BeTrue
              if ($multi) { $record.State.Locale.Value | Should -Contain 'Offline release notes' }
              if ($Bulk.Enrichment) {
                $record.State.Locale.Value | Should -Contain "Offline notes for $($record.State.Version)/$($record.State.RealVersion)"
              }
              if ($outgoing.Count) {
                Test-ObjectValueEqual (Get-ReleaseValues $legacy.Outgoing[0].State) (Get-ReleaseValues $outgoing[0].State) | Should -BeTrue
              }
            }
          }
        } finally { Close-ReplayPackageContext $task }
        @(Get-ChildItem -LiteralPath $Global:DumplingsCache -Force).Count | Should -Be 0
      }
    }
    if ($EvidencePath) {
      $name = if ($Bulk) { "bulk-$Id.json" } else { "$Id.json" }
      $records | ConvertTo-Json -Depth 70 | Set-Content -LiteralPath (Join-Path $EvidencePath $name)
    }
  }
  AfterAll { Remove-SingleReplay }
}
