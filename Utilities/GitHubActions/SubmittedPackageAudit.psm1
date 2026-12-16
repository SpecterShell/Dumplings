#Requires -Version 7.6
# SPDX-License-Identifier: Apache-2.0
<#
.SYNOPSIS
  Audit packages submitted by Automation runs from the retained status history.
.DESCRIPTION
  Automation previously published one status.json that each run overwrote. The runner
  now retains a rolling history (full and compact per-run snapshots) under history/.
  This module merges submitted task/version entries from the current status and that
  history, then checks each matching task Log/State snapshot for release-note issues,
  language mixing, installer metadata leaks, pending metadata, and missing timestamps.
#>

if (-not (Get-Command -Name ConvertFrom-Yaml -ErrorAction SilentlyContinue)) {
  Import-Module powershell-yaml -ErrorAction Stop
}

function Get-SubmissionAuditField {
  param ($InputObject, [string]$Name)
  if ($null -eq $InputObject) { return $null }
  if ($InputObject -is [System.Collections.IDictionary]) {
    if ($InputObject.Contains($Name)) { return $InputObject[$Name] }
    return $null
  }
  $Property = $InputObject.PSObject.Properties[$Name]
  if ($null -ne $Property) { return $Property.Value }
  return $null
}

function ConvertTo-SubmissionAuditText {
  param ($Value)
  if ($null -eq $Value) { return '' }
  if ($Value -is [string]) { return $Value }
  if ($Value -is [System.Collections.IDictionary]) { return [string]$Value }
  if ($Value -is [System.Collections.IEnumerable]) {
    return (($Value | ForEach-Object { ConvertTo-SubmissionAuditText $_ }) -join ' ')
  }
  return [string]$Value
}

function Read-SubmissionAuditYaml {
  param ([Parameter(Mandatory)][string]$Path)
  try {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    $Raw = [System.IO.File]::ReadAllText($Path)
    if ([string]::IsNullOrWhiteSpace($Raw)) { return $null }
    return ($Raw | ConvertFrom-Yaml -ErrorAction Stop)
  } catch {
    return $null
  }
}

function Read-SubmissionAuditJson {
  param ([Parameter(Mandatory)][string]$Path)
  return (Get-Content -LiteralPath $Path -Raw -ErrorAction Stop | ConvertFrom-Json -AsHashtable -ErrorAction Stop)
}

function Get-SubmissionAuditSnapshotVersion {
  param ($Snapshot)
  if ($null -eq $Snapshot) { return '' }
  $State = Get-SubmissionAuditField $Snapshot 'State'
  if ($State -is [System.Collections.IDictionary]) {
    $Value = Get-SubmissionAuditField $State 'Version'
    if (-not [string]::IsNullOrWhiteSpace([string]$Value)) { return [string]$Value }
  }
  return (ConvertTo-SubmissionAuditText (Get-SubmissionAuditField $Snapshot 'Version'))
}

function Get-SubmissionAuditLogIndex {
  param ([string]$Name)
  if ($Name -match '^Log_(\d+)$') { return [long]$Matches[1] }
  return -1
}

function Find-SubmissionAuditSnapshot {
  param (
    [Parameter(Mandatory)][string]$TasksRoot,
    [Parameter(Mandatory)][string]$TaskName,
    [Parameter(Mandatory)][string]$Version,
    [AllowNull()][string]$Identifier
  )
  $Result = [ordered]@{
    Snapshot      = $null
    SnapshotPath  = $null
    PrNumber      = $null
    PendingFields = @()
    MissingFields = @()
    MissingLocale = ''
  }
  $TaskDirectory = Join-Path $TasksRoot $TaskName
  if (-not (Test-Path -LiteralPath $TaskDirectory -PathType Container)) { return $Result }
  $DataPath = Join-Path $TaskDirectory 'Data.yaml'
  $Data = Read-SubmissionAuditYaml $DataPath
  if ($null -ne $Data) {
    $Submissions = Get-SubmissionAuditField $Data 'Submissions'
    if ($Submissions -is [System.Collections.IDictionary]) {
      $SubmissionMatches = [System.Collections.Generic.List[object]]::new()
      foreach ($Key in @($Submissions.Keys)) {
        $Entry = $Submissions[$Key]
        $EntryId = ConvertTo-SubmissionAuditText (Get-SubmissionAuditField $Entry 'PackageIdentifier')
        $EntryVersion = ConvertTo-SubmissionAuditText (Get-SubmissionAuditField $Entry 'PackageVersion')
        if ($EntryVersion -cne $Version) { continue }
        if (-not [string]::IsNullOrWhiteSpace($Identifier) -and -not [string]::IsNullOrWhiteSpace($EntryId) -and $EntryId -ine $Identifier) { continue }
        $SubmissionMatches.Add([pscustomobject]@{ Key = [string]$Key; Entry = $Entry })
      }
      if ($SubmissionMatches.Count -gt 0) {
        $Selected = $SubmissionMatches | Sort-Object @{ Expression = { Get-SubmissionAuditLogIndex $_.Key } } | Select-Object -Last 1
        $Pr = Get-SubmissionAuditField $Selected.Entry 'PullRequestNumber'
        if ($null -ne $Pr) { $Result.PrNumber = [int]$Pr }
        $LogPath = Join-Path $TaskDirectory ($Selected.Key + '.yaml')
        if (Test-Path -LiteralPath $LogPath -PathType Leaf) {
          $Snapshot = Read-SubmissionAuditYaml $LogPath
          if ($null -ne $Snapshot) {
            $Result.Snapshot = $Snapshot
            $Result.SnapshotPath = $LogPath
          }
        }
      }
    }
    $PendingMetadata = @(Get-SubmissionAuditField $Data 'PendingMetadata')
    $Fields = [System.Collections.Generic.List[string]]::new()
    foreach ($Pending in $PendingMetadata) {
      if ($null -eq $Pending) { continue }
      $Target = Get-SubmissionAuditField $Pending 'Target'
      $PendingVersion = ConvertTo-SubmissionAuditText (Get-SubmissionAuditField $Target 'PackageVersion')
      if ($PendingVersion -cne $Version) { continue }
      foreach ($Field in @(Get-SubmissionAuditField $Pending 'PendingFields')) {
        $Text = ConvertTo-SubmissionAuditText $Field
        if (-not [string]::IsNullOrWhiteSpace($Text) -and -not $Fields.Contains($Text)) { $Fields.Add($Text) }
      }
      if ($null -eq $Result.PrNumber) {
        $Pr = Get-SubmissionAuditField $Pending 'PullRequestNumber'
        if ($null -ne $Pr) { $Result.PrNumber = [int]$Pr }
      }
    }
    $Result.PendingFields = @($Fields)
  }
  if ($null -eq $Result.Snapshot) {
    $Candidates = @(Get-ChildItem -LiteralPath $TaskDirectory -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq 'State.yaml' -or $_.Name -like 'Log_*.yaml' })
    $Matching = [System.Collections.Generic.List[object]]::new()
    foreach ($File in $Candidates) {
      $Snapshot = Read-SubmissionAuditYaml $File.FullName
      if ($null -eq $Snapshot) { continue }
      if ((Get-SubmissionAuditSnapshotVersion $Snapshot) -cne $Version) { continue }
      $Matching.Add([pscustomobject]@{ File = $File; Snapshot = $Snapshot })
    }
    if ($Matching.Count -gt 0) {
      $Numeric = @($Matching | Where-Object { $_.File.BaseName -match '^Log_\d+$' })
      if ($Numeric.Count -gt 0) {
        $Selected = $Numeric | Sort-Object @{ Expression = { Get-SubmissionAuditLogIndex $_.File.BaseName } } | Select-Object -Last 1
      } else {
        $Timestamp = @($Matching | Where-Object { $_.File.BaseName -match '^Log_\d{8}T\d{6}Z$' })
        if ($Timestamp.Count -gt 0) { $Selected = $Timestamp | Sort-Object { $_.File.Name } | Select-Object -Last 1 }
        else { $Selected = $Matching | Sort-Object { $_.File.Name } | Select-Object -Last 1 }
      }
      $Result.Snapshot = $Selected.Snapshot
      $Result.SnapshotPath = $Selected.File.FullName
    }
  }
  if ($null -ne $Result.Snapshot) {
    $Ice = Get-SubmissionAuditField $Result.Snapshot 'IceSnapshot'
    if ($null -ne $Ice) {
      $Missing = [System.Collections.Generic.List[string]]::new()
      foreach ($Field in @(Get-SubmissionAuditField $Ice 'MissingFields')) {
        $Text = ConvertTo-SubmissionAuditText $Field
        if (-not [string]::IsNullOrWhiteSpace($Text) -and -not $Missing.Contains($Text)) { $Missing.Add($Text) }
      }
      $Result.MissingFields = @($Missing)
      $Target = Get-SubmissionAuditField $Ice 'Target'
      $Locale = ConvertTo-SubmissionAuditText (Get-SubmissionAuditField $Target 'PackageLocale')
      if (-not [string]::IsNullOrWhiteSpace($Locale)) { $Result.MissingLocale = $Locale }
    }
  }
  return $Result
}

function Add-SubmissionAuditTask {
  param (
    [Parameter(Mandatory)][hashtable]$Submissions,
    $Task,
    [AllowNull()][string]$RunKey
  )
  if ($null -eq $Task) { return }
  if ((Get-SubmissionAuditField $Task 'submitted') -ne $true) { return }
  $Name = ConvertTo-SubmissionAuditText (Get-SubmissionAuditField $Task 'name')
  if ([string]::IsNullOrWhiteSpace($Name) -or $Name.StartsWith('#')) { return }
  $Identifier = ConvertTo-SubmissionAuditText (Get-SubmissionAuditField $Task 'identifier')
  if ([string]::IsNullOrWhiteSpace($Identifier)) { return }
  $Version = ConvertTo-SubmissionAuditText (Get-SubmissionAuditField $Task 'packageVersion')
  if ([string]::IsNullOrWhiteSpace($Version)) { $Version = ConvertTo-SubmissionAuditText (Get-SubmissionAuditField $Task 'version') }
  if ([string]::IsNullOrWhiteSpace($Version)) { return }
  $Key = ($Name + '|' + $Identifier + '|' + $Version).ToLowerInvariant()
  if (-not $Submissions.ContainsKey($Key)) {
    $Submissions[$Key] = [ordered]@{
      TaskName   = $Name
      Identifier = $Identifier
      Version    = $Version
      RunKeys    = [System.Collections.Generic.List[string]]::new()
    }
  }
  if (-not [string]::IsNullOrWhiteSpace($RunKey) -and -not $Submissions[$Key].RunKeys.Contains($RunKey)) {
    $Submissions[$Key].RunKeys.Add($RunKey)
  }
}

function ConvertTo-SubmissionAuditEvidence {
  param ([AllowNull()][string]$Text, [int]$Maximum = 180)
  if ($null -eq $Text) { return '' }
  $Value = [regex]::Replace($Text, '\s+', ' ').Trim()
  if ($Value.Length -gt $Maximum) { return $Value.Substring(0, $Maximum) + '...' }
  return $Value
}

function Get-SubmissionAuditLine {
  param ([string]$Text, [string]$Pattern, [int]$Maximum = 180)
  foreach ($Line in ($Text -split '\r?\n')) {
    if ($Line -match $Pattern) { return (ConvertTo-SubmissionAuditEvidence $Line $Maximum) }
  }
  return ''
}

function New-SubmissionAuditFinding {
  param ([string]$Code, [string]$Severity, [string]$Locale, [string]$Message, [string]$Evidence)
  return [ordered]@{ code = $Code; severity = $Severity; locale = $Locale; message = $Message; evidence = $Evidence }
}

function Get-SubmissionAuditFindings {
  param ([Parameter(Mandatory)]$SnapshotInfo, [int]$ReleaseNotesMaxLength = 10000)
  $Findings = [System.Collections.Generic.List[object]]::new()
  $Snapshot = $SnapshotInfo.Snapshot
  $State = Get-SubmissionAuditField $Snapshot 'State'
  if ($State -isnot [System.Collections.IDictionary]) { $State = $Snapshot }
  $Notes = @{}
  $Urls = @{}
  foreach ($Entry in @(Get-SubmissionAuditField $State 'Locale')) {
    if ($null -eq $Entry) { continue }
    $Locale = (ConvertTo-SubmissionAuditText (Get-SubmissionAuditField $Entry 'Locale')).Trim()
    $Key = ConvertTo-SubmissionAuditText (Get-SubmissionAuditField $Entry 'Key')
    $Value = ConvertTo-SubmissionAuditText (Get-SubmissionAuditField $Entry 'Value')
    if ($Key -eq 'ReleaseNotes') { $Notes[$Locale] = $Value }
    elseif ($Key -eq 'ReleaseNotesUrl') { $Urls[$Locale] = $Value }
  }
  $Pending = [System.Collections.Generic.List[string]]::new()
  foreach ($Field in @($SnapshotInfo.PendingFields) + @($SnapshotInfo.MissingFields)) {
    $Text = ConvertTo-SubmissionAuditText $Field
    if (-not [string]::IsNullOrWhiteSpace($Text) -and -not $Pending.Contains($Text)) { $Pending.Add($Text) }
  }
  $ReleaseTime = ConvertTo-SubmissionAuditText (Get-SubmissionAuditField $State 'ReleaseTime')
  if ([string]::IsNullOrWhiteSpace($ReleaseTime)) {
    $Findings.Add((New-SubmissionAuditFinding 'missing-release-time' 'info' '' 'ReleaseTime is missing from the snapshot' ''))
  }
  if ($Pending.Count -gt 0) {
    $Findings.Add((New-SubmissionAuditFinding 'pending-metadata' 'warning' $SnapshotInfo.MissingLocale 'Pending metadata fields remain' ($Pending -join ', ')))
  }
  $InstallerUrlPattern = '(?i)https?://\S+\.(?:exe|msi|msix|appx|appxbundle|msixbundle|dmg|pkg|deb|rpm|apk|appimage|zip|7z|tar\.gz)(?:\?|\s|$|\))'
  $HashPattern = '(?i)(?:\b[A-Fa-f0-9]{64}\b|\b(?:sha-?256|sha256sum|checksum|md5)\b)'
  $MetadataLinePattern = '(?im)^\s*(?:installer(?:\s+url)?|download(?:\s+(?:url|link))?|sha-?256(?:sum)?|checksum|md5)\s*[:：]'
  $RawMarkdownPattern = '(?m)^\s{0,3}#{1,6}\s+|\[[^\]\r\n]+\]\([^)\r\n]+\)|\*\*[^*\r\n]+\*\*'
  $CjkPattern = '[\u4e00-\u9fff]'
  $EnglishSentencePattern = '(?i)(?:^|[\s,.;:()])(?:[a-z][a-z''-]{1,}\s+){4,}[a-z][a-z''-]{1,}'
  $MachineUrlPattern = '(?i)(?:\.json(?:$|\?)|\.xml(?:$|\?)|/api/|/feed(?:/|$|\?)|/rss(?:/|$|\?)|/appcast(?:/|$|\?))'
  if ($Notes.Count -eq 0) {
    $Evidence = if ($Pending.Count -gt 0) { 'Pending: ' + ($Pending -join ', ') } elseif ($Urls.Count -gt 0) { 'ReleaseNotesUrl locales: ' + ((@($Urls.Keys) | Sort-Object) -join ', ') } else { 'No ReleaseNotes entries' }
    $Findings.Add((New-SubmissionAuditFinding 'no-release-notes' 'info' $SnapshotInfo.MissingLocale 'No ReleaseNotes in snapshot' $Evidence))
  } else {
    foreach ($Locale in @($Urls.Keys)) {
      if (-not [string]::IsNullOrWhiteSpace($Locale) -and -not $Notes.ContainsKey($Locale)) {
        $Findings.Add((New-SubmissionAuditFinding 'missing-release-notes-locale' 'warning' $Locale 'ReleaseNotesUrl exists without ReleaseNotes for this locale' (ConvertTo-SubmissionAuditEvidence ([string]$Urls[$Locale]))))
      }
    }
    foreach ($Locale in @($Notes.Keys)) {
      $Text = [string]$Notes[$Locale]
      if ([string]::IsNullOrWhiteSpace($Text)) {
        $Findings.Add((New-SubmissionAuditFinding 'empty-release-notes' 'warning' $Locale 'ReleaseNotes is empty' ''))
        continue
      }
      if ($Text.Length -gt $ReleaseNotesMaxLength) {
        $Findings.Add((New-SubmissionAuditFinding 'release-notes-too-long' 'error' $Locale "ReleaseNotes exceeds $ReleaseNotesMaxLength characters" ("$($Text.Length) characters")))
      }
      if (-not $Urls.ContainsKey($Locale)) {
        $Findings.Add((New-SubmissionAuditFinding 'missing-release-notes-url' 'info' $Locale 'ReleaseNotes exists without ReleaseNotesUrl for this locale' ''))
      }
      if ($Text -match $InstallerUrlPattern) {
        $Findings.Add((New-SubmissionAuditFinding 'installer-link-in-release-notes' 'warning' $Locale 'ReleaseNotes contains an installer/artifact download URL' (Get-SubmissionAuditLine $Text $InstallerUrlPattern)))
      }
      if ($Text -match $HashPattern) {
        $Findings.Add((New-SubmissionAuditFinding 'hash-in-release-notes' 'warning' $Locale 'ReleaseNotes contains a checksum or hash' (Get-SubmissionAuditLine $Text $HashPattern)))
      }
      if ($Text -match $MetadataLinePattern) {
        $Findings.Add((New-SubmissionAuditFinding 'installer-metadata-in-release-notes' 'warning' $Locale 'ReleaseNotes contains an installer/checksum metadata line' (Get-SubmissionAuditLine $Text $MetadataLinePattern)))
      }
      $Normalized = [regex]::Replace($Text, 'https?://\S+', ' ')
      if ($Locale -notmatch '^zh(?:-|$)' -and $Normalized -match $CjkPattern) {
        $Findings.Add((New-SubmissionAuditFinding 'mixed-language-release-notes' 'warning' $Locale 'Non-Chinese locale contains Chinese text' (Get-SubmissionAuditLine $Normalized $CjkPattern)))
      } elseif ($Locale -match '^zh(?:-|$)' -and $Normalized -match $EnglishSentencePattern) {
        $Findings.Add((New-SubmissionAuditFinding 'mixed-language-release-notes' 'warning' $Locale 'Chinese locale contains an English sentence' (Get-SubmissionAuditLine $Normalized $EnglishSentencePattern)))
      }
      if ($Normalized -match $RawMarkdownPattern) {
        $Findings.Add((New-SubmissionAuditFinding 'raw-markdown-in-release-notes' 'warning' $Locale 'ReleaseNotes still contains raw Markdown syntax' (Get-SubmissionAuditLine $Normalized $RawMarkdownPattern)))
      }
    }
  }
  foreach ($Locale in @($Urls.Keys)) {
    $Url = [string]$Urls[$Locale]
    if ([string]::IsNullOrWhiteSpace($Url)) {
      $Findings.Add((New-SubmissionAuditFinding 'empty-release-notes-url' 'warning' $Locale 'ReleaseNotesUrl is empty' ''))
      continue
    }
    if ($Url -match $MachineUrlPattern) {
      $Findings.Add((New-SubmissionAuditFinding 'non-human-release-notes-url' 'warning' $Locale 'ReleaseNotesUrl points to a machine feed or API' (ConvertTo-SubmissionAuditEvidence $Url)))
    }
  }
  return $Findings
}

function ConvertTo-SubmissionAuditMarkdown {
  param ([Parameter(Mandatory)]$Payload)
  $Lines = [System.Collections.Generic.List[string]]::new()
  $Lines.Add('# Submitted package audit')
  $Lines.Add('')
  $Lines.Add(("Generated: $($Payload.generatedAt)"))
  $Lines.Add('')
  $Lines.Add('| Metric | Value |')
  $Lines.Add('| --- | --- |')
  $Lines.Add(("| Runs scanned | $($Payload.summary.runsScanned) |"))
  $Lines.Add(("| Submitted packages | $($Payload.summary.submittedPackages) |"))
  $Lines.Add(("| Packages with findings | $($Payload.summary.packagesWithFindings) |"))
  $Lines.Add(("| Findings | $($Payload.summary.findingCount) |"))
  $Lines.Add('')
  if (@($Payload.summary.byCode.Keys).Count -gt 0) {
    $Lines.Add('| Code | Count |')
    $Lines.Add('| --- | --- |')
    foreach ($Code in @($Payload.summary.byCode.Keys)) { $Lines.Add(("| $Code | $($Payload.summary.byCode[$Code]) |")) }
    $Lines.Add('')
  }
  $Lines.Add('## Findings')
  $Lines.Add('')
  $Lines.Add('| Task | Version | PR | Locale | Code | Evidence |')
  $Lines.Add('| --- | --- | --- | --- | --- | --- |')
  foreach ($Finding in @($Payload.findings)) {
    $Pr = if ($null -ne $Finding.prNumber) { '#' + [string]$Finding.prNumber } else { '' }
    $Evidence = ([string]$Finding.evidence).Replace('|', '\|')
    $Lines.Add(("| $($Finding.task) | $($Finding.version) | $Pr | $($Finding.locale) | $($Finding.code) | $Evidence |"))
  }
  return ($Lines -join [Environment]::NewLine) + [Environment]::NewLine
}

function Invoke-SubmittedPackageAudit {
  [CmdletBinding()]
  param (
    [Parameter(Mandatory)][ValidateNotNullOrWhiteSpace()][string]$StatusDirectory,
    [Parameter(Mandatory)][ValidateNotNullOrWhiteSpace()][string]$TasksPath,
    [Parameter(Mandatory)][ValidateNotNullOrWhiteSpace()][string]$OutputFile,
    [AllowNull()][string]$MarkdownFile,
    [AllowNull()][string]$StepSummaryPath,
    [ValidateRange(1, 1000)][int]$MaxHistoryRuns = 256,
    [ValidateRange(100, 20000)][int]$ReleaseNotesMaxLength = 10000,
    [datetimeoffset]$NowUtc = [datetimeoffset]::UtcNow
  )
  $StatusDirectory = [System.IO.Path]::GetFullPath($StatusDirectory)
  $TasksPath = [System.IO.Path]::GetFullPath($TasksPath)
  $StatusFile = Join-Path $StatusDirectory 'status.json'
  if (-not (Test-Path -LiteralPath $StatusFile -PathType Leaf)) { throw "Status file not found: $StatusFile" }
  $Submissions = @{}
  $RunKeys = [System.Collections.Generic.List[string]]::new()
  $Current = Read-SubmissionAuditJson $StatusFile
  $CurrentRunKey = ConvertTo-SubmissionAuditText (Get-SubmissionAuditField $Current 'runKey')
  if (-not [string]::IsNullOrWhiteSpace($CurrentRunKey)) { $null = $RunKeys.Add($CurrentRunKey) }
  foreach ($Task in @(Get-SubmissionAuditField $Current 'tasks')) { Add-SubmissionAuditTask -Submissions $Submissions -Task $Task -RunKey $CurrentRunKey }
  $HistoryIndexPath = Join-Path $StatusDirectory 'history/index.json'
  if (Test-Path -LiteralPath $HistoryIndexPath -PathType Leaf) {
    try {
      $HistoryIndex = Read-SubmissionAuditJson $HistoryIndexPath
      $HistoryCount = 0
      foreach ($Run in @(Get-SubmissionAuditField $HistoryIndex 'runs')) {
        if ($HistoryCount -ge $MaxHistoryRuns) { break }
        $RelativePath = ConvertTo-SubmissionAuditText (Get-SubmissionAuditField $Run 'path')
        if ([string]::IsNullOrWhiteSpace($RelativePath)) { continue }
        $RunPath = Join-Path $StatusDirectory $RelativePath
        if (-not (Test-Path -LiteralPath $RunPath -PathType Leaf)) { continue }
        $RunKey = ConvertTo-SubmissionAuditText (Get-SubmissionAuditField $Run 'runKey')
        if (-not [string]::IsNullOrWhiteSpace($RunKey) -and $RunKeys.Contains($RunKey)) { continue }
        try { $RunData = Read-SubmissionAuditJson $RunPath } catch { Write-Warning "Audit skipped unreadable history run ${RunPath}: $($_.Exception.Message)"; continue }
        if (-not [string]::IsNullOrWhiteSpace($RunKey)) { $null = $RunKeys.Add($RunKey) }
        $HistoryCount++
        foreach ($Task in @(Get-SubmissionAuditField $RunData 'tasks')) { Add-SubmissionAuditTask -Submissions $Submissions -Task $Task -RunKey $RunKey }
      }
    } catch {
      Write-Warning "Audit could not read status history index: $($_.Exception.Message)"
    }
  }
  $Findings = [System.Collections.Generic.List[object]]::new()
  $Packages = [System.Collections.Generic.List[object]]::new()
  $SnapshotMissing = [System.Collections.Generic.List[object]]::new()
  foreach ($Item in @($Submissions.Values | Sort-Object TaskName, Identifier, Version)) {
    $SnapshotInfo = Find-SubmissionAuditSnapshot -TasksRoot $TasksPath -TaskName $Item.TaskName -Version $Item.Version -Identifier $Item.Identifier
    $LocalFindings = @()
    $SnapshotRelative = ''
    if ($null -eq $SnapshotInfo.Snapshot) {
      $SnapshotMissing.Add([ordered]@{ task = $Item.TaskName; identifier = $Item.Identifier; version = $Item.Version })
      $LocalFindings = @(New-SubmissionAuditFinding 'snapshot-not-found' 'warning' '' 'No Log/State snapshot matches the submitted version' '')
    } else {
      $SnapshotRelative = [System.IO.Path]::GetRelativePath($TasksPath, [string]$SnapshotInfo.SnapshotPath)
      $LocalFindings = @(Get-SubmissionAuditFindings -SnapshotInfo $SnapshotInfo -ReleaseNotesMaxLength $ReleaseNotesMaxLength)
    }
    $Codes = @($LocalFindings | ForEach-Object { $_.code } | Sort-Object -Unique)
    foreach ($Finding in $LocalFindings) {
      $Findings.Add([ordered]@{
        task = $Item.TaskName; identifier = $Item.Identifier; version = $Item.Version; prNumber = $SnapshotInfo.PrNumber;
        code = $Finding.code; severity = $Finding.severity; locale = $Finding.locale; message = $Finding.message; evidence = $Finding.evidence
      })
    }
    $Packages.Add([ordered]@{
      task = $Item.TaskName; identifier = $Item.Identifier; version = $Item.Version; prNumber = $SnapshotInfo.PrNumber; snapshot = $SnapshotRelative; findingCodes = $Codes
    })
  }
  $SeverityOrder = @{ error = 0; warning = 1; info = 2 }
  $SortedFindings = @($Findings | Sort-Object @{ Expression = { $SeverityOrder[[string]$_.severity] } }, task, identifier, version, code, locale)
  $ByCode = [ordered]@{}
  $BySeverity = [ordered]@{}
  foreach ($Finding in $SortedFindings) {
    $Code = [string]$Finding.code
    if (-not $ByCode.Contains($Code)) { $ByCode[$Code] = 0 }
    $ByCode[$Code]++
    $Severity = [string]$Finding.severity
    if (-not $BySeverity.Contains($Severity)) { $BySeverity[$Severity] = 0 }
    $BySeverity[$Severity]++
  }
  $PackagesWithFindings = @($Packages | Where-Object { @($_.findingCodes).Count -gt 0 }).Count
  $Payload = [ordered]@{
    schemaVersion = 1
    generatedAt = $NowUtc.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture)
    source = [ordered]@{ statusFile = $StatusFile; runs = @($RunKeys) }
    summary = [ordered]@{
      runsScanned = $RunKeys.Count
      submittedPackages = $Submissions.Count
      auditedPackages = @($Packages | Where-Object { $_.snapshot }).Count
      packagesWithFindings = $PackagesWithFindings
      findingCount = $SortedFindings.Count
      byCode = $ByCode
      bySeverity = $BySeverity
    }
    findings = $SortedFindings
    packages = @($Packages)
    snapshotsNotFound = @($SnapshotMissing)
  }
  $OutputFull = [System.IO.Path]::GetFullPath($OutputFile)
  $OutputParent = Split-Path -Parent $OutputFull
  if (-not [string]::IsNullOrWhiteSpace($OutputParent)) { $null = New-Item -ItemType Directory -Path $OutputParent -Force }
  [System.IO.File]::WriteAllText($OutputFull, ($Payload | ConvertTo-Json -Depth 12), [System.Text.UTF8Encoding]::new($false))
  $Markdown = ConvertTo-SubmissionAuditMarkdown -Payload $Payload
  if (-not [string]::IsNullOrWhiteSpace($MarkdownFile)) {
    $MarkdownFull = [System.IO.Path]::GetFullPath($MarkdownFile)
    $MarkdownParent = Split-Path -Parent $MarkdownFull
    if (-not [string]::IsNullOrWhiteSpace($MarkdownParent)) { $null = New-Item -ItemType Directory -Path $MarkdownParent -Force }
    [System.IO.File]::WriteAllText($MarkdownFull, $Markdown, [System.Text.UTF8Encoding]::new($false))
  }
  if (-not [string]::IsNullOrWhiteSpace($StepSummaryPath)) {
    [System.IO.File]::AppendAllText($StepSummaryPath, $Markdown, [System.Text.UTF8Encoding]::new($false))
  }
  return $Payload
}

Export-ModuleMember -Function Invoke-SubmittedPackageAudit
