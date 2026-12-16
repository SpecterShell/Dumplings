#Requires -Version 7.6
param([object[]]$Policies = (& "$PSScriptRoot/RepresentativePolicies.ps1"))

Describe 'Custom guarded real effects replay' {
  BeforeAll {
    $root = (Resolve-Path "$PSScriptRoot/../../..").Path
    Import-Module "$root/Core/Libraries/Execution.psm1" -Global
    . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package, Content.Html, Content.Format
    . "$root/Modules/Dumplings.Plugins/Tests/Support/LegacyTaskModels/Import.ps1"
    . "$PSScriptRoot/../custom/NativeReplay.ps1"
    function global:Write-Log { param($Object, $Level) }
    function global:Show-Markdown { param([Parameter(ValueFromPipeline)]$InputObject) process {} }
    $fixture = Get-Content "$root/Conformance/task-decisions/ordinary.v1.json" -Raw | ConvertFrom-Json -AsHashtable
    function Invoke-GuardedEnrichment($Context) {
      if ($failure -eq 'enrichment') { throw 'required enrichment failed' }
      $Context.CurrentState.Locale += @{ Locale = 'en-US'; Key = 'ReleaseNotes'; Value = 'offline notes' }
    }
    function Invoke-Code($this, $Code) { & $Code }
    function Observe($Code, $Case, $Gate, $Enabled, $Failure, [switch]$Legacy, [bool]$Dry = $false) {
      $directory = Join-Path $TestDrive ([guid]::NewGuid().ToString())
      $null = New-Item $directory -ItemType Directory
      $null = New-Item (Join-Path $directory Script.ps1) -ItemType File
      $Global:DumplingsPreference = @{ Dry = $Dry; Force = [bool]$Case.force; EnableWrite = $Enabled; EnableMessage = $Enabled; EnableSubmit = $Enabled }
      $claims = [Collections.Concurrent.ConcurrentDictionary[string, string]]::new([StringComparer]::OrdinalIgnoreCase)
      $Global:DumplingsStorage = @{ __DumplingsWinGetSubmissionClaims = $claims }
      $pubClaims = [Collections.Concurrent.ConcurrentDictionary[string, string]]::new([StringComparer]::OrdinalIgnoreCase)
      $Global:DumplingsSessionStorage = [ordered]@{
        ClaimNamespaces = [Collections.Concurrent.ConcurrentDictionary[string, Collections.Concurrent.ConcurrentDictionary[string, string]]]::new([StringComparer]::Ordinal)
      }
      $Global:DumplingsSessionStorage.ClaimNamespaces['winget.publication.destination'] = $pubClaims
      $properties = @{ Name = 'Fixture'; Path = $directory; Config = @{ WinGetIdentifier = 'Example.2.2.2'; CheckVersionOnly = [bool]$Case.checkVersionOnly }; Services = @{ publish = @($stubPub) } }
      $task = if ($Legacy) { [PackageTask]::new($properties) }
      else { New-DumplingsPackageTaskContext -Properties $properties }
      if ($null -ne $Case.last) {
        $task.Status.Clear()
        $task.LastState = @{ Version = $Case.last.version; RealVersion = $Case.last.version; Installer = @($Case.last.urls | ForEach-Object { @{ InstallerUrl = $_ } }); Locale = @() }
      }
      $task.CurrentState.Version = '2.0'
      $task.CurrentState.Installer = @($fixture.release.assets | ForEach-Object { @{ InstallerUrl = $_.browser_download_url } })
      # Every supported index (2 or -1) matches 2; Snagit prefixes the major with 20.
      if ($Gate -eq 'year') { $task.Config.WinGetIdentifier = 'Example.202.202.202' }
      if ($Gate -eq 'reject') { $task.Config.WinGetIdentifier = 'Example.9.9.9' }
      if ($Failure -eq 'claim') {
        $pubClaims[$task.Config.WinGetIdentifier] = 'Other'
        $pubClaims['Example.202.202.202'] = 'Other'
        $pubClaims['Example.2.2.2'] = 'Other'
      }
      $script:submitted = [Collections.Generic.List[string]]::new()
      $script:queued = [Collections.Generic.List[string]]::new()
      $script:failure = $Failure
      $errorText = $null
      $block = [scriptblock]::Create($Code)
      if (!$Legacy) { $block = ConvertTo-NativeCustomReplay $block }
      try { Invoke-Code $task $block } catch { $errorText = $_.Exception.GetBaseException().Message }
      finally {
        if ($Legacy) { $task.Dispose() }
        else { $task.ArtifactOwner.Dispose() }
      }
      $logPath = Join-Path $directory Log_1.yaml
      $written = if (Test-Path $logPath) { Get-Content $logPath -Raw } else { $null }
      $observation = @{
        State = $task.CurrentState; Prior = $task.LastState; Flags = $task.Status.ToArray(); Logs = $task.Logs.ToArray()
        MessageEnabled = $task.MessageEnabled; Queue = $script:queued.ToArray(); Submitted = $script:submitted.ToArray()
        Written = $written; Error = $errorText; Claims = @($pubClaims.Keys | Sort-Object)
        DiskFiles = @(Get-ChildItem -LiteralPath $directory -File -Filter '*.yaml' | Select-Object -ExpandProperty Name)
      }
      return $observation
    }
    Mock Send-QueuedTelegramMessage -ModuleName TaskEffects {
      $script:queued.Add($Message)
      if ($script:failure -eq 'message') { throw 'transport failed' }
      [pscustomobject]@{ State = 'Pending' }
    }
    $savedPubProvider = Get-DumplingsTaskDeliveryProvider -Kind 'Publication'
    $stubPub = [pscustomobject]@{ Id = 'offline-pub'; ManifestPath = 'manifests'; Config = @{ Mode = 'Commit'; Branch = 'master' }; Reader = $null; Writer = $null; PullRequest = $null }
    Register-DumplingsTaskDeliveryProvider -Kind 'Publication' -Handlers @{
      SelectPublications     = { param($Pubs, $Cfg) @($Pubs) }
      InvokePublication      = {
        param($Pub, $Task, $Dry, $OutPath, $Skip, $Logger, $IsRec)
        $claimRes = Request-DumplingsClaim -Namespace 'winget.publication.destination' -Key $Task.Config.WinGetIdentifier -Owner $Task.Name
        if (-not $claimRes.Acquired) { return [ordered]@{ Status = 'SkippedClaim'; TargetId = $Pub.Id } }
        $script:submitted.Add($Task.CurrentState.Version)
        if ($script:failure -eq 'submit') { throw 'submission failed' }
        if ($script:failure -eq 'archive-second' -and $script:submitted.Count -eq 2) { throw 'archive submission failed' }
        [ordered]@{ Status = 'Planned'; TargetId = $Pub.Id }
      }
      SaveReceipt            = {}
      ResumePublicationPlan  = {}
      GetDestinationClaimKey = { param($K, $O, $R, $Id, $M, $P, $Mo, $B) "$P" }
    }
    Mock Register-PackageTaskCachedInstallerSignature -ModuleName TaskEffects {
      if ($script:failure -eq 'write') { throw 'write preparation failed' }
    }
    Mock Invoke-WebRequest { throw 'Network forbidden in offline replay' }
    Mock Invoke-RestMethod { throw 'Network forbidden in offline replay' }
  }
  It 'matches real guards, effects and failures for <File>' -ForEach $Policies {
    $count = 0
    foreach ($case in $fixture.cases) {
      foreach ($gate in @($MatchingGate, 'reject')) {
        foreach ($enabled in $false, $true) {
          $old = Observe -Code $BeforeReplay -Case $case -Gate $gate -Enabled $enabled -Failure '' -Legacy
          $new = Observe -Code $AfterReplay -Case $case -Gate $gate -Enabled $enabled -Failure ''
          Test-ObjectValueEqual $old $new | Should -BeTrue -Because "$File / $($case.id) / $gate / enabled=$enabled"
          ($old.Flags -join '|') | Should -BeExactly $case.expected.status
          if ('Message' -in $case.expected.effects) { $old.MessageEnabled | Should -BeTrue }
          if ($enabled -and 'Write' -in $case.expected.effects) { $old.Written | Should -Match 'offline notes' }
          if (!$enabled) { $old.Submitted.Count | Should -Be 0; $old.Queue.Count | Should -Be 0; $old.Written | Should -BeNullOrEmpty }
          $expectedSubmits = 0
          if ($enabled -and 'Submit' -in $case.expected.effects -and $Group -ne 'manual-warning') {
            if ($Group -eq 'archive-resubmission') { $expectedSubmits = 1 + [int]($case.expected.status -notmatch 'New') }
            elseif ($gate -ne 'reject') { $expectedSubmits = 1 }
          }
          $old.Submitted.Count | Should -Be $expectedSubmits
          if ($enabled -and 'Message' -in $case.expected.effects) { $old.Queue.Count | Should -BeGreaterThan 0 }
          $count++
        }
      }
    }
    foreach ($failure in 'enrichment', 'submit', 'claim', 'write', 'message', 'archive-second') {
      $case = $fixture.cases.Where({ $_.id -eq 'updated-and-changed' })[0]
      $old = Observe -Code $BeforeReplay -Case $case -Gate $MatchingGate -Enabled $true -Failure $failure -Legacy
      $new = Observe -Code $AfterReplay -Case $case -Gate $MatchingGate -Enabled $true -Failure $failure
      Test-ObjectValueEqual $old $new | Should -BeTrue -Because "$File / failure=$failure"
      if ($failure -eq 'enrichment') { $old.Error | Should -Match 'required enrichment'; $old.Written | Should -BeNullOrEmpty; $old.Submitted.Count | Should -Be 0 }
      if ($failure -eq 'submit' -and $Group -ne 'manual-warning') { $old.Error | Should -Match 'submission failed' }
      if ($failure -eq 'claim') { $old.Submitted.Count | Should -Be 0 }
      if ($failure -eq 'write') { $old.Error | Should -Match 'write preparation failed'; $old.Submitted.Count | Should -Be 0; $old.Queue.Count | Should -Be 0 }
      if ($failure -eq 'message') { $old.Error | Should -BeNullOrEmpty; $old.MessageEnabled | Should -BeTrue }
      if ($failure -eq 'archive-second' -and $Group -eq 'archive-resubmission') {
        $old.Error | Should -BeNullOrEmpty
        $old.Submitted.Count | Should -Be 2
        $old.Logs -join '|' | Should -Match 'archive submission failed'
      }
      $count++
    }
    foreach ($invalid in $fixture.validation) {
      # Exercise the real checker before any metadata or effect boundary.
      $invalidCode = '$this.CurrentState = ' + (ConvertTo-Json $invalid.candidate -Compress -Depth 8 | ForEach-Object {
          "ConvertFrom-Json -AsHashtable -InputObject '" + $_.Replace("'", "''") + "'"
        }) + "`r`n"
      $case = $fixture.cases[0]
      $old = Observe -Code ($invalidCode + $BeforeReplay) -Case $case -Gate $MatchingGate -Enabled $true -Failure '' -Legacy
      $new = Observe -Code ($invalidCode + $AfterReplay) -Case $case -Gate $MatchingGate -Enabled $true -Failure ''
      Test-ObjectValueEqual $old $new | Should -BeTrue -Because "$File / validation=$($invalid.id)"
      $old.Error | Should -BeLike "*$($invalid.errorMessage)*"
      $old.Submitted.Count | Should -Be 0
      $count++
    }
    $dryCase = $fixture.cases.Where({ $_.id -eq 'updated-and-changed' })[0]
    $dryObs = Observe -Code $AfterReplay -Case $dryCase -Gate $MatchingGate -Enabled $true -Failure '' -Dry $true
    $dryObs.DiskFiles.Count | Should -Be 0
    $dryObs.Written | Should -BeNullOrEmpty
    $count | Should -Be (42 + $fixture.validation.Count)
  }
  AfterAll {
    if ($savedPubProvider) { Register-DumplingsTaskDeliveryProvider -Kind 'Publication' -Handlers $savedPubProvider }
    Remove-Item Function:\Write-Log, Function:\Show-Markdown -ErrorAction Ignore
  }
}
