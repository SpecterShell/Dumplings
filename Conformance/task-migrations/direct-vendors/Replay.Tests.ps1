#Requires -Version 7.6
param([string]$BaselinePath)

BeforeDiscovery {
  $cases = @(
    @{ Id = 'Cjwdev.ADInfo.Free'; History = 'Log_20260506T171143Z.yaml' }
    @{ Id = 'Cjwdev.ADPhotoEdit.Bulk.Trial'; History = 'Log_20260506T171144Z.yaml' }
    @{ Id = 'Cjwdev.ADPhotoEdit.Free'; History = 'Log_20260506T171146Z.yaml' }
    @{ Id = 'Cjwdev.ADTidy.Free'; History = 'Log_20260506T171147Z.yaml' }
    @{ Id = 'Cjwdev.FilePermissionsCheck'; History = 'Log_20260506T171149Z.yaml' }
    @{ Id = 'Cjwdev.GetLocalAdminsGUI'; History = 'Log_20260506T171150Z.yaml' }
    @{ Id = 'Cjwdev.GroupManager.Free'; History = 'Log_20260506T171152Z.yaml' }
    @{ Id = 'Cjwdev.ManagedServiceAccountsGUI'; History = 'Log_20260903T102750Z.yaml' }
    @{ Id = 'Cjwdev.NTFSPermissionsReporter.Free'; History = 'Log_20260911T120000Z.yaml' }
    @{ Id = 'Cjwdev.ProcessPrompt'; History = 'Log_20260506T171156Z.yaml' }
    @{ Id = 'Cjwdev.ServiceCredentialsManager.Free'; History = 'Log_20260506T171158Z.yaml' }
    @{ Id = 'Cjwdev.ServicePermissionsReporter'; History = 'Log_20250719T041710Z.yaml' }
    @{ Id = 'Invantive.InvantiveAuthenticator'; History = 'Log_20261109T171543Z.yaml' }
    @{ Id = 'Invantive.InvantiveBridgeForDevelopers'; History = 'Log_20261109T171540Z.yaml' }
    @{ Id = 'Invantive.InvantiveBusinessForOutlook'; History = 'Log_20261107T180910Z.yaml' }
    @{ Id = 'Invantive.InvantiveBusinessForWindows'; History = 'Log_20261109T171606Z.yaml' }
    @{ Id = 'Invantive.InvantiveCompositionForWord'; History = 'Log_20261107T180918Z.yaml' }
    @{ Id = 'Invantive.InvantiveControlForExcel'; History = 'Log_20261119T211146Z.yaml' }
    @{ Id = 'Invantive.InvantiveDataHub'; History = 'Log_20261107T180924Z.yaml' }
    @{ Id = 'Invantive.InvantiveDataLoader'; History = 'Log_20261119T211155Z.yaml' }
    @{ Id = 'Invantive.InvantiveEstateForOutlook'; History = 'Log_20261107T180926Z.yaml' }
    @{ Id = 'Invantive.InvantiveEstateForWindows'; History = 'Log_20261119T211221Z.yaml' }
    @{ Id = 'Invantive.InvantiveOptimizer'; History = 'Log_20261109T171621Z.yaml' }
    @{ Id = 'Invantive.InvantiveQueryTool'; History = 'Log_20261119T211223Z.yaml' }
    @{ Id = 'Invantive.InvantiveRuntime'; History = 'Log_20261119T211249Z.yaml' }
    @{ Id = 'Invantive.InvantiveStudio'; History = 'Log_20261119T211254Z.yaml' }
    @{ Id = 'Invantive.InvantiveSupportAssistant'; History = 'Log_20261119T211319Z.yaml' }
    @{ Id = 'Invantive.InvantiveWebService'; History = 'Log_20261107T180948Z.yaml' }
  )
}

Describe 'Direct vendor ETag migration' -Tag Offline {
  BeforeAll {
    $root = (Resolve-Path "$PSScriptRoot/../../..").Path
    # The Git baseline predates the lifecycle-command refactor, not the release logic.
    $baselineCommit = 'f6d05d024dc6446f53b4461a1479392d2a0d3d32'
    if ($BaselinePath) {
      $BaselinePath = (Resolve-Path -LiteralPath $BaselinePath -ErrorAction Stop).Path
      $inventory = Import-Csv -LiteralPath "$BaselinePath/baseline.csv" -ErrorAction Stop
    }
    . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package, Content.Html, Content.Format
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
    function Read-FixtureVersion($Path) {
      if ($nestedName) { (Split-Path -Leaf $Path) | Should -BeExactly $nestedName }
      [IO.File]::ReadAllLines($Path)[0]
    }
    function Read-ProductVersionFromMsi {
      param([Parameter(ValueFromPipeline)]$Path)
      process { Read-FixtureVersion $Path }
    }
    function Get-AdvancedInstallerMsiInfo($Path, $Architecture) {
      $Architecture | Should -Be $readerArchitecture
      @{ DisplayVersion = Read-FixtureVersion $Path }
    }
    function Get-RedirectedUrl($Uri) {
      $Uri | Should -BeExactly $redirect
      $io.Add("Redirect:$Uri")
      $url.Replace(' ', '%20')
    }
    function Invoke-WebRequest($Uri, $Method) {
      if ($prefix -and $Uri -eq $prefix) {
        $io.Add("Page:$Uri")
        return @{ Links = @(@{ href = 'ignore.html' }, @{ href = $url }, @{ href = 'wrong.zip' }) }
      }
      if ($notes -and $Uri -eq $notes -and $notes.EndsWith('.txt')) {
        $io.Add("Notes:$Uri")
        if ($case -eq 'NotesFailure') { throw 'Fixture notes unavailable' }
        return @{ RawContentStream = [IO.MemoryStream]::new([Text.Encoding]::UTF8.GetBytes("Version $version`n`tOffline release notes`nVersion 0.0`nIgnore")) }
      }
      if ($Method -ne 'Head' -or $Uri -cne $url) { throw "Unexpected probe: $Method $Uri" }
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
      if (!$notes -or $Uri -cne $notes -or !$notes.EndsWith('.xml')) { throw "Unexpected source: $Uri" }
      $io.Add("Notes:$Uri")
      if ($case -eq 'NotesFailure') { throw 'Fixture notes unavailable' }
      $features = if ($Uri -eq 'https://cjwdev.com/Software/ADPhotoEdit/LatestVersionFree.xml') {
        @{ string = @('Offline release notes') }
      } else {
        @{ NewFeature = @(@{ Version = $version; Details = 'Offline release notes' }) }
      }
      @{ UpdateInformation = @{ VersionString = $version; NewFeatures = $features } }
    }
    function Get-ReleaseValues($state) {
      $copy = Copy-Object $state
      $null = $copy.Remove('ETag')
      $null = $copy.Remove('InstallerTracking')
      $null = $copy.Remove('InstallerSignatures')
      $copy
    }
  }

  It 'preserves acceptance and submission inputs for <Id>' -ForEach $cases {
    $dir = (New-Item "$TestDrive/$Id" -ItemType Directory).FullName
    Initialize-SingleReplay $dir
    $taskPath = "Tasks/$Id"
    $relative = "$Id/Script.ps1"
    $old = if ($BaselinePath) {
      $row = $inventory | Where-Object File -CEQ $relative
      $originalScript = "$BaselinePath/originals/$relative"
      (Get-FileHash -LiteralPath $originalScript -ErrorAction Stop).Hash | Should -BeExactly $row.Before
      [IO.File]::ReadAllText($originalScript)
    } else {
      $lines = git -C $root show "${baselineCommit}:$taskPath/Script.ps1"
      if ($LASTEXITCODE -ne 0) { throw "Cannot read $taskPath/Script.ps1 from $baselineCommit." }
      $lines -join "`n"
    }
    $scripts = @{ Legacy = [scriptblock]::Create($old); Tracking = [scriptblock]::Create([IO.File]::ReadAllText("$root/$taskPath/Script.ps1")) }
    $config = Get-Content -LiteralPath "$root/$taskPath/Config.yaml" -Raw | ConvertFrom-Yaml -Ordered
    $prior = Get-Content -LiteralPath "$root/$taskPath/$History" -Raw | ConvertFrom-Yaml -Ordered
    $url = $prior.Installer[0].InstallerUrl
    $multi = $prior.Installer.Count -eq 2
    $prior.ETag | Should -Not -BeNullOrEmpty
    foreach ($entry in $prior.Installer) {
      $entry.InstallerUrl | Should -BeExactly $url
      $entry.InstallerSha256 | Should -Match '^[0-9a-f]{64}$'
      $entry.InstallerSha256 | Should -BeExactly $prior.Installer[0].InstallerSha256
    }
    if ($multi) {
      $prior.Installer[0].Architecture | Should -BeExactly 'x86'
      $prior.Installer[1].Architecture | Should -BeExactly 'x64'
    }

    $prefix = [regex]::Match($old, '(?m)^\$Prefix = ''([^'']+)''').Groups[1].Value
    $redirect = [regex]::Match($old, 'Get-RedirectedUrl -Uri ''([^'']+)''').Groups[1].Value
    $notes = [regex]::Match($old, '(?:Invoke-WebRequest|Invoke-RestMethod) -Uri ''([^'']+\.(?:xml|txt))''').Groups[1].Value
    $nestedName = [regex]::Match($old, '(?:-RelativeFilePath|\$InstallerFile) ''([^'']+\.(?:msi|exe))''').Groups[1].Value
    $readerArchitecture = [regex]::Match($old, '-Architecture ''?(x64)\b').Groups[1].Value
    if (!$readerArchitecture) { $readerArchitecture = $null }
    $historicalTag = @($prior.ETag)[0]
    $records = [ordered]@{}
    foreach ($case in 'Verify', 'Fast', 'Refresh', 'New', 'Updated', 'Rollback', 'Rebuilt', 'Forced', 'MissingHash', 'NotesFailure') {
      $records[$case] = @{}
      foreach ($route in 'Legacy', 'Tracking') {
        $isLegacy = $route -eq 'Legacy'
        if ($route -eq 'Legacy' -and $case -eq 'MissingHash') { continue }
        if ($case -eq 'NotesFailure' -and !$notes) { continue }
        $global:CustomSingleEvents = [Collections.Generic.List[object]]::new()
        $io = [Collections.Generic.List[string]]::new()
        $work = (New-Item "$dir/$case/$route" -ItemType Directory -Force).FullName
        $Global:DumplingsCache = (New-Item "$work/cache" -ItemType Directory).FullName
        $Global:DumplingsPreference = @{ Dry = $false; EnableWrite = $true; EnableSubmit = $true; EnableMessage = $false }
        if ($case -eq 'Forced') { $Global:DumplingsPreference.Force = $true }
        $Global:DumplingsStorage = @{ __DumplingsWinGetSubmissionClaims = [Collections.Concurrent.ConcurrentDictionary[string, string]]::new() }
        $version = switch ($case) { Updated { '9999.0' } Rollback { '0.0.1' } default { $prior.Version } }
        $fixture = if ($case -in 'Fast', 'Refresh', 'MissingHash') { 'Verify' } else { $case }
        $payload = "$dir/$fixture.payload"
        if (!(Test-Path -LiteralPath $payload)) {
          if ($nestedName) {
            $nested = (New-Item "$dir/$fixture-nested" -ItemType Directory).FullName
            [IO.File]::WriteAllLines("$nested/$nestedName", @($version, $fixture))
            [IO.Compression.ZipFile]::CreateFromDirectory($nested, $payload)
          } else {
            [IO.File]::WriteAllLines($payload, @($version, $fixture))
          }
        }
        if ($case -ne 'New') {
          $state = if ($route -eq 'Tracking' -and $case -in 'Fast', 'Refresh') { Copy-Object $records.Verify.Tracking.State } else { Copy-Object $prior }
          if ($case -notin 'Fast', 'Refresh' -or $route -eq 'Legacy') {
            $verifyHash = (Get-FileHash -LiteralPath "$dir/Verify.payload").Hash
            foreach ($entry in $state.Installer) { $entry.InstallerSha256 = $verifyHash }
            if ($case -eq 'MissingHash') { $state.Installer[-1].Remove('InstallerSha256') }
            if (-not $isLegacy) {
              $state.Remove('ETag')
              $state.Remove('InstallerSignatures')
              $artifacts = [ordered]@{}
              for ($idx = 0; $idx -lt @($state.Installer).Count; $idx++) {
                $inst = $state.Installer[$idx]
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
                  AcceptedValues        = @($historicalTag)
                  Sha256                = if ($inst.Contains('InstallerSha256')) { [string]$inst.InstallerSha256 } else { '' }
                  Version               = [string]$state.Version
                  RealVersion           = [string]$state['RealVersion']
                }
              }
              $state['InstallerTracking'] = [ordered]@{ SchemaVersion = 1; Artifacts = $artifacts }
            }
          }
          if ($isLegacy) {
            $state | ConvertTo-Yaml -OutFile "$work/State.yaml"
          } else {
            [ordered]@{ StateFormat = 2; State = $state } | ConvertTo-Yaml -OutFile "$work/Log_1.yaml"
          }
        }
        $etag = if ($case -in 'Verify', 'Fast', 'MissingHash') { $historicalTag } else { '"' + $case + '"' }
        Copy-Item -LiteralPath "$root/$taskPath/Script.ps1" -Destination $work
        if (-not $isLegacy -and (Test-Path -LiteralPath "$root/$taskPath/Ice.ps1")) {
          Copy-Item -LiteralPath "$root/$taskPath/Ice.ps1" -Destination "$work/Ice.ps1"
          if ($Id -like 'Cjwdev.*' -and (Test-Path -LiteralPath "$root/Tasks/Cjwdev.Changelog")) {
            Copy-Item -LiteralPath "$root/Tasks/Cjwdev.Changelog" -Destination (Join-Path (Split-Path $work -Parent) 'Cjwdev.Changelog') -Recurse -Force
          }
        }
        $task = New-ReplayPackageContext $Id $work $config -Legacy:$isLegacy
        if ($Id -like 'Cjwdev.*') {
          Mock Invoke-WebRequest -ModuleName TaskIce {
            if ($notes -and $Uri -eq $notes -and $notes.EndsWith('.txt')) {
              $io.Add("Notes:$Uri")
              if ($case -eq 'NotesFailure') { throw 'Fixture notes unavailable' }
              $productTitle = [regex]::Match((Get-Content -LiteralPath "$root/$taskPath/Ice.ps1" -Raw), "-Product '([^']+)'").Groups[1].Value
              return @{ RawContentStream = [IO.MemoryStream]::new([Text.Encoding]::UTF8.GetBytes("$productTitle`n`nVersion $version`n`tOffline release notes`nVersion 0.0`nIgnore")) }
            }
            throw "Unexpected Ice web request: $Uri"
          }
          Mock Invoke-RestMethod -ModuleName TaskIce {
            if (!$notes -or $Uri -cne $notes -or !$notes.EndsWith('.xml')) { throw "Unexpected Ice XML request: $Uri" }
            $io.Add("Notes:$Uri")
            if ($case -eq 'NotesFailure') { throw 'Fixture notes unavailable' }
            $productTitle = [regex]::Match((Get-Content -LiteralPath "$root/$taskPath/Ice.ps1" -Raw), "-Product '([^']+)'").Groups[1].Value
            if ($Uri -eq 'https://cjwdev.com/Software/ADPhotoEdit/LatestVersionFree.xml') {
              return [xml]"<UpdateInformation><ProductName>$productTitle</ProductName><VersionString>$version</VersionString><NewFeatures><string>Offline release notes</string></NewFeatures></UpdateInformation>"
            }
            return [xml]"<UpdateInformation><ProductName>$productTitle</ProductName><VersionString>$version</VersionString><NewFeatures><NewFeature><Version>$version</Version><Details>Offline release notes</Details></NewFeature></NewFeatures></UpdateInformation>"
          }
        }
        $acceptedBefore = Copy-Object $task.LastState
        $global:CustomSingleTask = $task
        try {
          Invoke-ReplayPackageScript $task $scripts[$route] -Legacy:$isLegacy
          $outgoing = @($global:CustomSingleEvents.Where({ $_.Action -eq 'Submit' }))
          $outgoing.Count | Should -Be ([int]($case -in 'Updated', 'Rollback', 'Rebuilt', 'Forced', 'MissingHash', 'NotesFailure'))
          foreach ($request in @($io -like 'GET:*') + @($io -like 'HEAD:*')) {
            $request.Substring($request.IndexOf(':') + 1) | Should -BeExactly $url
          }
          if ($route -eq 'Tracking') {
            @($io -like 'Notes:*').Count | Should -Be ([int]($notes -and $case -notin 'Verify', 'Fast', 'Refresh'))
          }
          $downloads = @($io -like 'GET:*').Count
          $downloads | Should -Be ([int]($case -notin 'Verify', 'Fast' -or ($case -eq 'Verify' -and $route -eq 'Tracking')))
          $record = @{ State = Copy-Object $task.CurrentState; Outgoing = $outgoing; IO = $io.ToArray(); Written = [bool]$task.WrittenStatePath }
          $record.Written | Should -Be ($case -ne 'Fast' -and ($route -eq 'Tracking' -or $case -ne 'Verify'))
          if ($route -eq 'Legacy') {
            [bool]$task.Config.IgnorePRCheck | Should -Be ($case -in 'Rebuilt', 'NotesFailure')
          }
          if ($route -eq 'Tracking') {
            $record.Candidate = Copy-Object $task.PendingTaskUpdate.CandidateState
            Test-ObjectValueEqual (Get-ReleaseValues $record.Candidate) (Get-ReleaseValues $record.State) | Should -BeTrue
          }
          $records[$case][$route] = $record
          if ($route -eq 'Tracking') {
            [bool]$task.Config.IgnorePRCheck | Should -BeFalse
            if ($case -in 'Verify', 'Fast', 'Refresh') {
              Test-ObjectValueEqual (Get-ReleaseValues $record.State) (Get-ReleaseValues $acceptedBefore) |
                Should -BeTrue -Because "$case must retain accepted release values; logs: $($task.Logs -join '; ')"
              $record.State.InstallerTracking.Artifacts.Count | Should -Be $prior.Installer.Count
            } elseif ($case -eq 'MissingHash') {
              $task.PendingTaskUpdate.Outcome | Should -Be 'Rebuilt'
              foreach ($entry in $record.State.Installer) {
                $entry.InstallerSha256 | Should -BeExactly (Get-FileHash -LiteralPath $payload).Hash
              }
            } else {
              $legacy = $records[$case].Legacy
              Test-ObjectValueEqual (Get-ReleaseValues $legacy.State) (Get-ReleaseValues $record.State) | Should -BeTrue
              if ($notes -and $case -ne 'NotesFailure') { $record.State.Locale.Value | Should -Contain 'Offline release notes' }
              if ($outgoing.Count) {
                Test-ObjectValueEqual (Get-ReleaseValues $legacy.Outgoing[0].State) (Get-ReleaseValues $outgoing[0].State) | Should -BeTrue
              }
            }
          }
        } finally { Close-ReplayPackageContext $task }
        @(Get-ChildItem -LiteralPath $Global:DumplingsCache -Force).Count | Should -Be 0
      }
    }
  }
  AfterAll { Remove-SingleReplay }
}
