#Requires -Version 7.6
param(
  [Parameter(Mandatory)][string[]]$Directories,
  [string]$TasksRoot
)

Describe 'Historical projection: <Directory>' -ForEach @($Directories | ForEach-Object { @{ Directory = $_ } }) {
  BeforeAll {
    $ErrorActionPreference = 'Stop'
    $root = (Resolve-Path "$PSScriptRoot/../../..").ProviderPath
    Import-Module "$PSScriptRoot/Compare-Policy.psm1"
    Import-Module powershell-yaml
    Import-Module "$root/Core/Libraries/Logging.psm1" -Global
    . "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package, Content.Html, Content.Format, Source.GitHubRelease
    . "$root/Modules/Dumplings.Plugins/Tests/Support/LegacyTaskModels/Import.ps1"
    . "$PSScriptRoot/Compare-ReplayTask.ps1"
    . "$PSScriptRoot/Compare-ContextCapture.ps1"
    $previousPreference = Get-Variable DumplingsPreference -Scope Global -ErrorAction Ignore
    $savedPreference = $previousPreference.Value
    $Global:DumplingsPreference = @{ Force = $true; Dry = $true }

    function Get-ByteHash ([byte[]]$Bytes) { [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Bytes)) }
    function Get-ProjectionHash ($Value) {
      $json = ConvertTo-Json -InputObject $Value -Depth 100 -Compress -WarningAction Stop
      Get-ByteHash ([Text.Encoding]::UTF8.GetBytes($json))
    }
    function Invoke-FixtureEnrichment ($Context) {
      foreach ($entry in $history.GetEnumerator()) { $Context.CurrentState[$entry.Key] = Copy-Object $entry.Value }
    }
    function Get-Projection ($Code, [bool]$Enrich, [bool]$Frozen) {
      # The receiver constructor needs an existing script, but this fixture has no State.yaml
      # or provider callbacks. Use only the explicitly loaded history and task configuration.
      $taskDir = "$PSScriptRoot/../legacy/qyzhg.Prism"
      $versionOnly = [bool]$settings.CheckVersionOnly
      $task = if ($Frozen) { [CompareReplayTask]::new($taskDir, $versionOnly) } else { New-OrdinaryReplayContext $taskDir $versionOnly }
      try {
        $task.Name = $name
        $task.Config = $settings
        $task.Status.Clear()
        $task.LastState = Copy-Object $history
        $task.CurrentState = if ($Enrich) {
          [ordered]@{
            Version   = $history.Version
            Installer = @(foreach ($item in $history.Installer) { [ordered]@{ InstallerUrl = $item.InstallerUrl } })
            Locale    = @()
          }
        } else { Copy-Object $history }
        if ($settings.Notes) { $task.Logs.Add($settings.Notes) }
        Invoke-OrdinaryReplaySuffix $task $Code $Frozen
        if (($task.Actions -join '|') -cne 'Print|Write|Message|Submit' -or ($task.Status -join '|') -cne 'Changed|Updated') {
          throw "Unexpected forced lifecycle: $($task.Status -join '|'); $($task.Actions -join '|')"
        }
        if (!(Test-ObjectValueEqual $history $task.Written)) { throw 'Written state differs from the supplied historical release.' }
        # Hash submission inputs, rendered messages and effects without running the manifest engine.
        $state = $task.CurrentState
        [ordered]@{
          Submission  = Get-ProjectionHash ([ordered]@{
              Identifier        = $settings.WinGetNewPackageIdentifier ?? $settings.WinGetNewIdentifier ?? $settings.WinGetPackageIdentifier ?? $settings.WinGetIdentifier
              Version           = $state.Contains('RealVersion') ? $state.RealVersion : $state.Version
              Installer = $state.Installer; Locale = $state.Locale; ReleaseTime = $state.ReleaseTime
              ReplaceInstallers = [bool]$settings.WinGetReplaceMode
            })
          Observation = Get-ProjectionHash ([ordered]@{
              State = $state; Written = $task.Written; Status = $task.Status.ToArray()
              Actions = $task.Actions.ToArray(); Logs = $task.Logs.ToArray(); Printed = $task.Printed; Queued = $task.Queued
            })
        }
      } finally {
        if (!$Frozen) { $task.ArtifactOwner.Dispose() }
      }
    }
  }

  AfterAll {
    if ($previousPreference) { $Global:DumplingsPreference = $savedPreference }
    else { Remove-Variable DumplingsPreference -Scope Global -ErrorAction Ignore }
  }

  It 'compares every staged pair with the task history when available' {
    $batch = [IO.Path]::GetFileName($Directory)
    $rows = @(Import-Csv -LiteralPath (Join-Path (Split-Path $Directory) inventory.csv) | Where-Object Batch -CEQ $batch)
    if (!$rows.Count) { throw "No staged inventory for $batch" }
    $records = [Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal)
    $output = Join-Path $Directory historical-results.json
    $report = [ordered]@{ SchemaVersion = 1; Batch = $batch; Complete = $false; Results = $records }
    [IO.File]::WriteAllText($output, (ConvertTo-Json $report -Depth 5))
    foreach ($row in $rows) {
      $key = $row.File
      $record = [ordered]@{ Status = 'error'; Stage = 'policy'; Reason = $null; BeforeScriptSha256 = $null; AfterScriptSha256 = $null
        StateSha256 = $null; ConfigSha256 = $null; BeforeProjectionSha256 = $null; AfterProjectionSha256 = $null
        BeforeSubmissionSha256 = $null; AfterSubmissionSha256 = $null
      }
      $records.Add($key, $record)
      try {
        if ($key -cnotmatch '^[^<>:"/\\|?*]+/[^<>:"/\\|?*]+\.ps1$' -or $key.Split('/')[0] -in '.', '..') { throw "Invalid staged key: $key" }
        $name = $key.Split('/')[0]
        $before = Join-Path $Directory "before/$key"
        $after = Join-Path $Directory "after/$key"
        $record.BeforeScriptSha256 = (Get-FileHash -LiteralPath $before).Hash
        $record.AfterScriptSha256 = (Get-FileHash -LiteralPath $after).Hash
        $policy = Get-BatchReplayPolicy -BeforePath $before -AfterPath $after
        $record.Stage = 'input'
        $resolvedTasksRoot = if (-not [string]::IsNullOrWhiteSpace($TasksRoot)) { $TasksRoot } else { Join-Path $root 'Tasks' }
        $taskDir = Join-Path $resolvedTasksRoot $name
        $numericLogs = @(Get-ChildItem -LiteralPath $taskDir -Filter 'Log_*.yaml' -File -ErrorAction Ignore |
            Where-Object { $_.BaseName -match '^Log_\d+$' } |
            Sort-Object { [long]($_.BaseName.Substring(4)) })
        $stateFile = $null
        $history = $null
        if ($numericLogs.Count -gt 0) {
          $stateFile = $numericLogs[-1].FullName
          $bytes = [IO.File]::ReadAllBytes($stateFile)
          $record.StateSha256 = Get-ByteHash $bytes
          $snapshot = ConvertFrom-Yaml -Yaml ([Text.Encoding]::UTF8.GetString($bytes)) -Ordered
          if ($snapshot -isnot [Collections.IDictionary] -or $snapshot.StateFormat -ne 2 -or $snapshot.State -isnot [Collections.IDictionary]) {
            throw "Invalid v2 numeric snapshot '$stateFile'."
          }
          $history = $snapshot.State
        } else {
          $legacyStateFile = Join-Path $taskDir State.yaml
          if (![IO.File]::Exists($legacyStateFile)) { $record.Status = 'skip'; $record.Reason = 'No readable snapshot or State.yaml'; continue }
          $bytes = [IO.File]::ReadAllBytes($legacyStateFile)
          $record.StateSha256 = Get-ByteHash $bytes
          $parsed = ConvertFrom-Yaml -Yaml ([Text.Encoding]::UTF8.GetString($bytes)) -Ordered
          if ($parsed -is [Collections.IDictionary] -and $parsed.StateFormat -eq 2) {
            throw "Checkpoint '$legacyStateFile' has no numeric release snapshots."
          }
          $history = $parsed
        }
        if ($history -isnot [Collections.IDictionary] -or [string]::IsNullOrWhiteSpace($history.Version)) {
          throw 'Task history does not contain a versioned package state.'
        }
        $bytes = [IO.File]::ReadAllBytes((Join-Path $taskDir Config.yaml))
        $record.ConfigSha256 = Get-ByteHash $bytes
        $settings = ConvertFrom-Yaml -Yaml ([Text.Encoding]::UTF8.GetString($bytes)) -Ordered
        if ($settings -isnot [Collections.IDictionary]) { throw 'Config.yaml is not a mapping.' }
        $record.Stage = 'before'
        $old = Get-Projection ([scriptblock]::Create($policy.Before)) $policy.Enrich $true
        $record.BeforeProjectionSha256 = $old.Observation
        $record.BeforeSubmissionSha256 = $old.Submission
        $record.Stage = 'after'
        $new = Get-Projection ([scriptblock]::Create($policy.After)) $policy.Enrich $false
        $record.AfterProjectionSha256 = $new.Observation
        $record.AfterSubmissionSha256 = $new.Submission
        $record.Stage = 'compare'
        if ($old.Observation -cne $new.Observation -or $old.Submission -cne $new.Submission) { throw 'Historical projection hashes differ.' }
        $record.Status = 'pass'
      } catch { $record.Reason = $_.Exception.Message }
    }
    $report.Complete = $true
    [IO.File]::WriteAllText($output, (ConvertTo-Json $report -Depth 5) + [Environment]::NewLine)
    $failed = @($records.Values | Where-Object Status -EQ 'error')
    if ($failed.Count) { throw "$($failed.Count) file(s) failed. First error: $($failed[0].Reason). See $output" }
  }
}
