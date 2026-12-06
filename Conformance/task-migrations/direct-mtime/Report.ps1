#Requires -Version 7.4
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../../..").Path
$evidence = "$root/Sandbox/Evidence/direct-tracking/mtime"
$snapshot = Import-Csv "$evidence/../baseline.csv"
$report = foreach ($row in $snapshot) {
  $path = "$evidence/../originals/$($row.File)"
  $legacy = [IO.File]::ReadAllText($path)
  if ($legacy -notmatch '\.LastState\.LastModified') { continue }
  if ((Get-FileHash -LiteralPath $path).Hash -cne $row.Before) { throw "Snapshot drift: $($row.File)" }
  $id = Split-Path $row.File -Parent
  $live = [IO.File]::ReadAllText("$root/Tasks/$($row.File)")
  $candidatePath = "$evidence/candidates/$($row.File)"
  $prepared = Test-Path -LiteralPath $candidatePath
  $replayed = $prepared -and ($live -ceq [IO.File]::ReadAllText($candidatePath)) -and
  (Test-Path -LiteralPath "$evidence/$id.json") -and
  ((Get-Content -LiteralPath "$evidence/$id.json" -Raw | ConvertFrom-Json).CandidateSha256 -ceq (Get-FileHash -LiteralPath $candidatePath).Hash)
  $reason = if ($replayed) {
    $summary = 'Offline candidate and submission-state replay passed; keeps older-timestamp guard and lower-version submissions without a duplicate-PR bypass.'
    if ($id -eq 'CORPME.Legalia') {
      $summary + ' Header-only changes no longer submit unchanged bytes.'
    } elseif ($legacy -match 'Get-ReleaseNotes') {
      $summary + ' Release-note date, text, and source failure replayed; header-only changes retain accepted metadata.'
    } else { $summary }
  } elseif ($prepared) {
    'Prepared only: awaits successful guarded replay against SkipOlderLastModified and application.'
  } elseif ($legacy -match '\.LastState\.ETag') {
    'Unsupported: standard validator selection does not combine independent ETag and LastModified checks.'
  } elseif ($id -eq 'TIMi.TIMi') {
    'Unsupported: the HTTP date is the package version, but ReadVersion receives the file and installer entry, not the download response.'
  } elseif ($id -in '360.NamiAI', 'Freedom.Freedom') {
    'Unsupported: separate URL availability probes and version-derived installer fanout control submission.'
  } elseif ($id -in 'Softland.Backup4all', 'Softland.FBackup') {
    'Deferred: task-specific submission guards and release metadata need dedicated replay.'
  } elseif ($id -eq 'BartelsMedia.PhraseExpress') {
    'Deferred: two installer entries, but the legacy version and date come from the EXE only.'
  } elseif ($legacy -match '\.LastState\.LastModified\w+') {
    'Deferred: per-artifact timestamp and hash gates require matching readers, selectors, and mixed-release replay.'
  } elseif ($legacy -match '\?t=\$\(Get-Date') {
    'Deferred: cache-busting request and stable outgoing URL must remain distinct; release metadata also needs replay.'
  } elseif ($legacy -match 'ProductCode|NestedInstallerFiles|Expand-TempArchive|Rename-Item|RealVersion') {
    'Deferred: installer-derived metadata, extraction, or additional version fields not exercised by this replay.'
  } elseif ($legacy -match 'Get-ReleaseNotes') {
    'Deferred: release-note source and metadata timing not exercised by this replay.'
  } else {
    'Deferred: installer discovery or custom reader not exercised by this replay.'
  }
  [pscustomobject]@{
    File        = $row.File
    Disposition = if ($replayed) { 'Migrated' } elseif ($prepared) { 'Prepared' } elseif ($reason.StartsWith('Unsupported:')) { 'Unsupported' } else { 'Deferred' }
    Reason      = $reason
  }
}
$report | Sort-Object File | Export-Csv -LiteralPath "$evidence/report.csv" -NoTypeInformation
$report | Group-Object Disposition | Select-Object Name, Count
