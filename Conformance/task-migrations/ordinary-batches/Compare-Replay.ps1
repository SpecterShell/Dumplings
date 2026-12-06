#Requires -Version 7.4
param ([Parameter(Mandatory)][object[]]$Policies)

Describe 'Extracted ordinary lifecycle' {
  BeforeAll {
    $root = (Resolve-Path "$PSScriptRoot/../../..").Path
    Import-Module "$root/Core/Libraries/Logging.psm1" -Global
    . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package, Content.Html, Content.Format, Source.GitHubRelease
    . "$root/Modules/Dumplings.Plugins/Tests/Support/LegacyTaskModels/Import.ps1"
    . "$PSScriptRoot/Compare-ReplayTask.ps1"
    . "$PSScriptRoot/Compare-ContextCapture.ps1"
    $fixture = Get-Content -Raw "$root/Conformance/task-decisions/ordinary.v1.json" | ConvertFrom-Json -AsHashtable
    $taskDir = "$PSScriptRoot/../legacy/qyzhg.Prism"
    $oldPreference = Get-Variable DumplingsPreference -Scope Global -ErrorAction Ignore
    $saved = $oldPreference.Value
    function Invoke-FixtureEnrichment($Context) {
      if ($FailEnrichment) {
        Write-DumplingsTaskLog -Context $Context -Message 'Starting required enrichment' -Level Info
        throw 'Fixture required enrichment failed.'
      }
      $Context.CurrentState.ReleaseTime = $fixture.release.published_at
      $Context.CurrentState.Locale += @{ Locale = 'en-US'; Key = 'ReleaseNotes'; Value = 'Offline enrichment' }
      Write-DumplingsTaskLog -Context $Context -Message 'Offline enrichment' -Level Info
    }
    function Get-Observation($Code, $Case, [bool]$Enrich, [bool]$FailEnrichment, [bool]$Frozen) {
      $Global:DumplingsPreference = @{ Dry = $true; Force = [bool]$Case.force }
      $versionOnly = [bool]$Case.checkVersionOnly
      $task = if ($Frozen) { [CompareReplayTask]::new($taskDir, $versionOnly) } else { New-OrdinaryReplayContext $taskDir $versionOnly }
      try {
        if ($null -ne $Case.last) {
          $task.Status.Clear()
          $task.LastState = @{ Version = $Case.last.version; Installer = @($Case.last.urls | ForEach-Object { @{ InstallerUrl = $_ } }); Locale = @() }
        }
        $task.CurrentState.Version = $fixture.release.tag_name.TrimStart('v')
        $task.CurrentState.Installer = @($fixture.release.assets | ForEach-Object { @{ InstallerUrl = $_.browser_download_url } })
        $effects = $Case.expected.effects
        if ($FailEnrichment) {
          try {
            Invoke-OrdinaryReplaySuffix $task $Code $Frozen
            throw 'Expected required enrichment to throw.'
          } catch { if ($_.Exception.Message -cne 'Fixture required enrichment failed.') { throw } }
          if ($task.PendingTaskUpdate.Completed) { throw 'Consumed the ticket despite failed enrichment.' }
          if ($task.Logs.Count -lt 2 -or $task.Logs[0] -notlike 'Updated:*' -or $task.Logs[-1] -cne 'Starting required enrichment') {
            throw 'Lost or reordered check logs before required enrichment failed.'
          }
          $effects = @()
        } else { Invoke-OrdinaryReplaySuffix $task $Code $Frozen }
        if (($task.Status -join '|') -cne $Case.expected.status -or ($task.Actions -join '|') -cne ($effects -join '|')) {
          throw "$($Case.id): unexpected status '$($task.Status -join '|')' or actions '$($task.Actions -join '|')'."
        }
        if ($task.CurrentState.Contains('ReleaseTime') -ne ($Enrich -and $Case.expected.enriched -and !$FailEnrichment)) { throw "$($Case.id): unexpected enrichment." }
        if (('Print' -in $effects -and !$task.Printed) -or ('Message' -in $effects -and !$task.Queued)) {
          throw "$($Case.id): missing rendered output."
        }
        return @{
          State = $task.CurrentState; Prior = $task.LastState; Flags = $task.Status.ToArray(); Logs = $task.Logs.ToArray()
          Actions = $task.Actions.ToArray(); Written = $task.Written; Printed = $task.Printed; Queued = $task.Queued
        }
      } finally {
        if (!$Frozen) { $task.ArtifactOwner.Dispose() }
      }
    }
  }
  AfterAll {
    if ($oldPreference) { $Global:DumplingsPreference = $saved }
    else { Remove-Variable DumplingsPreference -Scope Global -ErrorAction Ignore }
  }
  It 'checks policy <Id>' -ForEach $Policies {
    $oldCode = [scriptblock]::Create($Before)
    $newCode = [scriptblock]::Create($After)
    $cases = @($fixture.cases)
    if ($RecordCheck -and $Enrich) { $cases += $fixture.cases.Where({ $_.id -ceq 'updated-and-changed' })[0] }
    for ($i = 0; $i -lt $cases.Count; $i++) {
      $case = $cases[$i]
      $failure = $i -eq $fixture.cases.Count
      $oldResult = Get-Observation $oldCode $case $Enrich $failure $true
      $newResult = Get-Observation $newCode $case $Enrich $failure $false
      foreach ($field in $oldResult.Keys) {
        if (!(Test-ObjectValueEqual $oldResult[$field] $newResult[$field])) { throw "$($case.id): before/after mismatch in $field." }
      }
    }
  }
}
