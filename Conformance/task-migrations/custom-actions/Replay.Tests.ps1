#Requires -Version 7.6
param ([object[]]$Policies)

if (!$Policies) {
  . "$PSScriptRoot/Policy.ps1"
  $Policies = foreach ($key in (Import-PowerShellDataFile "$PSScriptRoot/Expected.psd1").Keys | Sort-Object) {
    $first = $true
    $clauses = foreach ($clause in $key.Split(';')) {
      $label, $actions = $clause.Split(':')
      "  '$label' {"
      if ($first) { '    Invoke-FixtureEnrichment $this'; $first = $false }
      foreach ($action in $actions.Split(',')) { "    `$this.$action()" }
      '  }'
    }
    $policy = Get-CustomActionPolicy ((@('switch -Regex ($this.Check()) {') + $clauses + '}') -join "`n")
    $policy.Id = $key
    $policy
  }
}

Describe 'Custom action offline replay' -Tag Offline {
  BeforeAll {
    $ErrorActionPreference = 'Stop'
    $root = (Resolve-Path "$PSScriptRoot/../../..").Path
    Import-Module powershell-yaml -Global
    Import-Module "$root/Core/Libraries/Logging.psm1" -Global
    . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package, Content.Html, Content.Format
    . "$root/Modules/Dumplings.Plugins/Tests/Support/LegacyTaskModels/Import.ps1"
    . "$PSScriptRoot/ReplayTask.ps1"
    . "$PSScriptRoot/../custom/NativeReplay.ps1"
    $fixture = Get-Content "$root/Conformance/task-decisions/ordinary.v1.json" -Raw | ConvertFrom-Json -AsHashtable
    $expected = Import-PowerShellDataFile "$PSScriptRoot/Expected.psd1"
    $savedPreference = Get-Variable DumplingsPreference -Scope Global -ErrorAction Ignore
    $savedStorage = Get-Variable DumplingsStorage -Scope Global -ErrorAction Ignore
    $oldPreference = $savedPreference.Value
    $oldStorage = $savedStorage.Value

    Mock Write-Host -ModuleName Logging {}
    Mock Show-Markdown -ModuleName TaskEffects {
      $replayTask.Effects.Add('P')
      $replayTask.Printed = [string]$InputObject
    }
    Mock Register-PackageTaskCachedInstallerSignature -ModuleName TaskEffects {
      $replayTask.Effects.Add('W')
    }
    Mock Send-QueuedTelegramMessage -ModuleName TaskEffects {
      $replayTask.Effects.Add('M')
      $messages.Add($Message)
      [pscustomobject]@{ State = 'Pending' }
    }
    $savedPubProvider = Get-DumplingsTaskDeliveryProvider -Kind 'Publication'
    $stubPub = [pscustomobject]@{ Id = 'offline-pub'; ManifestPath = 'manifests'; Config = @{ Mode = 'Commit'; Branch = 'master' }; Reader = $null; Writer = $null; PullRequest = $null }
    Register-DumplingsTaskDeliveryProvider -Kind 'Publication' -Handlers @{
      SelectPublications     = { param($Pubs, $Cfg) @($Pubs) }
      InvokePublication      = {
        param($Pub, $Task, $Dry, $OutPath, $Skip, $Logger, $IsRec)
        $Task.Effects.Add('S')
        $submissions.Add((Copy-Object $Task.CurrentState))
        # A submission log must refresh the queue even after the explicit message call.
        if ($Legacy) { $Task.Log('Offline manifest transport boundary', 'Info') }
        else { Write-DumplingsTaskLog -Context $Task -Message 'Offline manifest transport boundary' -Level Info }
        [ordered]@{ Status = 'Planned'; TargetId = $Pub.Id }
      }
      SaveReceipt            = {}
      ResumePublicationPlan  = {}
      GetDestinationClaimKey = { param($K, $O, $R, $Id, $M, $P, $Mo, $B) "$P" }
    }

    function Invoke-FixtureEnrichment($Context) {
      if ($Legacy) { $Context.Log('Offline enrichment', 'Info') }
      else { Write-DumplingsTaskLog -Context $Context -Message 'Offline enrichment' -Level Info }
      if ($failEnrichment) { throw 'Fixture enrichment failed.' }
      $Context.CurrentState.ReleaseTime = $fixture.release.published_at
      $Context.CurrentState.Locale += @{ Locale = 'en-US'; Key = 'ReleaseNotes'; Value = 'Offline enrichment' }
    }
    function Invoke-PolicySuffix($this, $Code) { & $Code }

    function Get-CustomObservation($Code, $Case, [bool]$Enabled, [bool]$FailEnrichment, [switch]$Legacy, [bool]$Dry = $false) {
      $ErrorActionPreference = 'Stop'
      $Global:DumplingsPreference = @{
        Force = [bool]$Case.force; Dry = $Dry; EnableWrite = $Enabled; EnableMessage = $Enabled; EnableSubmit = $Enabled
      }
      $Global:DumplingsStorage = @{
        __DumplingsWinGetSubmissionClaims = [Collections.Concurrent.ConcurrentDictionary[string, string]]::new([StringComparer]::OrdinalIgnoreCase)
      }
      $dir = New-Item (Join-Path $TestDrive ([guid]::NewGuid())) -ItemType Directory
      $null = New-Item (Join-Path $dir.FullName 'Script.ps1')
      $replayTask = if ($Legacy) {
        $legacyTask = [CustomActionReplayTask]::new($dir.FullName, [bool]$Case.checkVersionOnly)
        $legacyTask.Services = @{ publish = @($stubPub) }
        $legacyTask
      }
      else {
        New-DumplingsPackageTaskContext -Properties @{
          Name = 'CustomAction'; Path = $dir.FullName; Services = @{ publish = @($stubPub) }
          Config = @{ WinGetIdentifier = 'Example.CustomAction'; CheckVersionOnly = [bool]$Case.checkVersionOnly }
        } | Add-Member -PassThru -NotePropertyMembers @{
          Effects = [Collections.Generic.List[string]]::new(); Printed = $null
        }
      }
      $messages = [Collections.Generic.List[string]]::new()
      $submissions = [Collections.Generic.List[object]]::new()
      if ($null -ne $Case.last) {
        $replayTask.Status.Clear()
        $replayTask.LastState = @{ Version = $Case.last.version; Installer = @($Case.last.urls | ForEach-Object { @{ InstallerUrl = $_ } }); Locale = @() }
      }
      $replayTask.CurrentState.Version = $fixture.release.tag_name.TrimStart('v')
      $replayTask.CurrentState.Installer = @($fixture.release.assets | ForEach-Object { @{ InstallerUrl = $_.browser_download_url } })
      if ($Case.errorMessage) { $replayTask.CurrentState = $Case.candidate }
      $errorText = $null
      try { Invoke-PolicySuffix $replayTask $Code } catch { $errorText = $_.Exception.GetBaseException().Message }
      finally {
        if ($Legacy) { $replayTask.Dispose() }
        else { $replayTask.ArtifactOwner.Dispose() }
      }
      $wantedError = $FailEnrichment ? 'Fixture enrichment failed.' : $Case.errorMessage
      if (($null -eq $wantedError -and $null -ne $errorText) -or ($null -ne $wantedError -and $errorText -notlike "*$wantedError*")) {
        throw "$($Case.id): expected error '$wantedError', got '$errorText'."
      }
      $logPath = Join-Path $dir.FullName 'Log_1.yaml'
      $savedSnapshot = if (Test-Path -LiteralPath $logPath) { (Get-Content -LiteralPath $logPath -Raw | ConvertFrom-Yaml -Ordered).State }
      @{
        Effects = $replayTask.Effects -join ''; Printed = $replayTask.Printed
        Status = $replayTask.Status -join '|'; Logs = $replayTask.Logs.ToArray()
        State = $replayTask.CurrentState; Prior = $replayTask.LastState
        FollowLog = $replayTask.MessageEnabled; Queued = $messages.ToArray(); Submitted = $submissions.ToArray()
        Saved = $savedSnapshot
        DiskFiles = @(Get-ChildItem -LiteralPath $dir.FullName -File -Filter '*.yaml' | Select-Object -ExpandProperty Name)
      }
    }
  }
  AfterAll {
    if ($savedPubProvider) { Register-DumplingsTaskDeliveryProvider -Kind 'Publication' -Handlers $savedPubProvider }
    if ($savedPreference) { $Global:DumplingsPreference = $oldPreference }
    else { Remove-Variable DumplingsPreference -Scope Global -ErrorAction Ignore }
    if ($savedStorage) { $Global:DumplingsStorage = $oldStorage }
    else { Remove-Variable DumplingsStorage -Scope Global -ErrorAction Ignore }
  }
  It 'preserves ordered effects for <Id>' -ForEach $Policies {
    $oldCode = [scriptblock]::Create($Before)
    $newCode = ConvertTo-NativeCustomReplay ([scriptblock]::Create($After))
    $cases = @($fixture.cases) + @($fixture.validation)
    foreach ($case in $cases) {
      $status = $case.errorMessage ? 'New' : $case.expected.status
      $scheduled = if ($status -match 'Updated') { $expected[$Key][2] }
      elseif ($status -eq 'New' -and !$case.errorMessage) { $expected[$Key][0] }
      elseif ($status -eq 'Changed') { $expected[$Key][1] }
      elseif ($status -eq 'Rollbacked') { $expected[$Key][3] }
      else { '' }
      foreach ($enabled in $false, $true) {
        $beforeResult = Get-CustomObservation $oldCode $case $enabled $false -Legacy
        $afterResult = Get-CustomObservation $newCode $case $enabled $false
        foreach ($field in $beforeResult.Keys) {
          if (!(Test-ObjectValueEqual $beforeResult[$field] $afterResult[$field])) {
            throw "$($case.id), enabled=$enabled : before/after difference in ${field}."
          }
        }
        $effects = $enabled ? ($scheduled -creplace 'MS$', 'MSMM') : ($scheduled -creplace '[WMS]', '')
        if ($afterResult.Status -cne $status -or $afterResult.Effects -cne $effects -or
          $afterResult.FollowLog -ne $scheduled.Contains('M') -or
          [bool]$afterResult.Saved -ne ($enabled -and $scheduled.Contains('W'))) {
          throw "$($case.id), enabled=$enabled : expected '$status' / '$effects', got '$($afterResult.Status)' / '$($afterResult.Effects)'."
        }
        if ($afterResult.Saved -and ($afterResult.Saved.Version -cne $afterResult.State.Version -or
            ($afterResult.Saved.Installer.InstallerUrl -join '|') -cne ($afterResult.State.Installer.InstallerUrl -join '|'))) {
          throw 'Saved state did not contain the discovered version and installer URLs.'
        }
        if ($enabled -and $scheduled.Contains('S') -and !($afterResult.Submitted.Count -eq 1 -and
            (Test-ObjectValueEqual $afterResult.Submitted[0] $afterResult.State))) {
          throw 'Dry submission did not receive exactly one copy of the discovered state.'
        }
        if ($enabled -and $scheduled.EndsWith('MS') -and $afterResult.Queued[-1] -notlike '*Offline manifest transport boundary*') {
          throw 'The last queued payload did not include the post-submit log.'
        }
      }
    }
    if ($Enrich) {
      $case = $fixture.cases.Where({ $_.id -eq 'updated-and-changed' })[0]
      $a = Get-CustomObservation $oldCode $case $true $true -Legacy
      $b = Get-CustomObservation $newCode $case $true $true
      if (!(Test-ObjectValueEqual $a $b) -or $b.Effects -or $b.Status -cne 'Updated|Changed' -or $b.Logs[-1] -cne 'Offline enrichment') {
        throw 'Required enrichment failure lost diagnostics or allowed an effect.'
      }
    }
    $dryCase = $fixture.cases.Where({ $_.id -eq 'updated-and-changed' })[0]
    $dryObs = Get-CustomObservation $newCode $dryCase $true $false -Dry $true
    $dryObs.DiskFiles.Count | Should -Be 0
    $dryObs.Saved | Should -BeNullOrEmpty
  }
}
