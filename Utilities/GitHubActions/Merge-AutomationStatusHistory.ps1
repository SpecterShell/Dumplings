#Requires -Version 7.6
# SPDX-License-Identifier: Apache-2.0
<#
.SYNOPSIS
  Acquire prior status history from cache, retained workflow artifacts, and
  bounded live-Pages fallback, then merge with the current build's status.json
  into a clean GitHub Pages staging directory.
#>
[CmdletBinding(DefaultParameterSetName = 'Merge')]
param (
  [Parameter(Mandatory, ParameterSetName = 'Merge')][ValidateNotNullOrWhiteSpace()][string]$CurrentStatusFile,
  [Parameter(Mandatory, ParameterSetName = 'Merge')][ValidateNotNullOrWhiteSpace()][string]$HistoryCacheDirectory,
  [Parameter(Mandatory, ParameterSetName = 'Merge')][ValidateNotNullOrWhiteSpace()][string]$OutputDirectory,
  [Parameter(ParameterSetName = 'Merge')][AllowNull()][string]$Repository,
  [Parameter(ParameterSetName = 'Merge')][AllowNull()][string]$WorkflowName,
  [Parameter(ParameterSetName = 'Merge')][AllowNull()][string]$CurrentRunId,
  [Parameter(ParameterSetName = 'Merge')][AllowNull()][string]$Branch = 'main',
  [Parameter(ParameterSetName = 'Merge')][AllowNull()][string]$ArtifactName = 'status-page',
  [Parameter(ParameterSetName = 'Merge')][AllowNull()][string]$LivePagesBaseUrl,
  [Parameter(ParameterSetName = 'Merge')][AllowNull()][string]$GitHubToken,
  [AllowNull()][string]$PresetPath,
  [AllowNull()][string[]]$PatchPath,
  [Parameter(ParameterSetName = 'Merge')][AllowNull()][Nullable[int]]$MaxFullRuns,
  [Parameter(ParameterSetName = 'Merge')][AllowNull()][Nullable[int]]$MaxCompactRuns,
  [Parameter(ParameterSetName = 'Merge')][AllowNull()][Nullable[int]]$MaxAgeDays,
  [Parameter(ParameterSetName = 'Merge')][AllowNull()][Nullable[long]]$MaxTotalBytes,
  [Parameter(ParameterSetName = 'Merge')][AllowNull()][Nullable[datetimeoffset]]$NowUtc,
  [Parameter(ParameterSetName = 'Merge')][ValidateNotNullOrWhiteSpace()][string]$GitHubApiBaseUrl = 'https://api.github.com',
  [Parameter(ParameterSetName = 'Merge')][ValidateRange(1, 300)][int]$RequestTimeoutSeconds = 15,
  [Parameter(ParameterSetName = 'Merge')][ValidateRange(1, 300)][int]$DownloadTimeoutSeconds = 30,
  [Parameter(ParameterSetName = 'Merge')][switch]$SkipArtifactRecovery,
  [Parameter(ParameterSetName = 'Merge')][switch]$SkipLivePagesRecovery,
  [Parameter(ParameterSetName = 'Merge')][switch]$AllowLoopbackHttp,
  [Parameter(Mandatory, ParameterSetName = 'PrintConfig')][switch]$PrintOutputSubdirectory,
  [switch]$UseYamlFallback
)

$ErrorActionPreference = 'Stop'

$RepoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$StatusPluginRoot = Join-Path $RepoRoot 'Modules/Dumplings.Plugins/Plugins/Host.StatusReport'
$Defaults = Import-PowerShellDataFile -LiteralPath (Join-Path $StatusPluginRoot 'Defaults.psd1')
Import-Module (Join-Path $StatusPluginRoot 'Libraries/Reporting/StatusHistory.psm1') -Scope Local -ErrorAction Stop

$Utf8NoBom = [Text.UTF8Encoding]::new($false)
$MaxSingleSnapshotBytes = [long](16 * 1024 * 1024)
$EffectiveNowUtc = if ($null -ne $NowUtc) { $NowUtc.ToUniversalTime() } else { [datetimeoffset]::UtcNow }

function Resolve-StatusHistoryPresetConfig {
  param (
    [Parameter(Mandatory)][string]$RootPath,
    [Parameter(Mandatory)][hashtable]$DefaultValues,
    [AllowNull()][string]$ExplicitPresetPath,
    [AllowNull()][string[]]$ExplicitPatchPaths,
    [switch]$ForceFallback
  )

  $Config = @{
    HistoryFullRuns      = [int]$DefaultValues.HistoryFullRuns
    HistoryCompactRuns   = [int]$DefaultValues.HistoryCompactRuns
    HistoryMaxAgeDays    = [int]$DefaultValues.HistoryMaxAgeDays
    HistoryMaxTotalBytes = [long]$DefaultValues.HistoryMaxTotalBytes
    OutputSubdirectory   = [string]$DefaultValues.OutputSubdirectory
  }

  $EntryPreset = if (-not [string]::IsNullOrWhiteSpace($ExplicitPresetPath)) {
    if ([IO.Path]::IsPathRooted($ExplicitPresetPath)) { $ExplicitPresetPath } else { Join-Path $RootPath $ExplicitPresetPath }
  } else {
    Join-Path $RootPath 'Preset.yaml'
  }
  if (-not (Test-Path -LiteralPath $EntryPreset -PathType Leaf)) {
    return $Config
  }

  $Visited = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
  $HasYamlCmd = (-not $ForceFallback) -and ($null -ne (Get-Command -Name ConvertFrom-Yaml -ErrorAction Ignore))

  $CleanYamlScalar = {
    param ([string]$RawVal)
    $Trimmed = $RawVal.Trim()
    if ($Trimmed.Length -ge 2 -and (($Trimmed[0] -eq "'" -and $Trimmed[-1] -eq "'") -or ($Trimmed[0] -eq '"' -and $Trimmed[-1] -eq '"'))) {
      return $Trimmed.Substring(1, $Trimmed.Length - 2)
    }
    # Strip trailing YAML comment outside quotes (e.g. "3 # hours")
    $NoComment = [regex]::Replace($Trimmed, '\s+#.*$', '').Trim()
    if ($NoComment.Length -ge 2 -and (($NoComment[0] -eq "'" -and $NoComment[-1] -eq "'") -or ($NoComment[0] -eq '"' -and $NoComment[-1] -eq '"'))) {
      return $NoComment.Substring(1, $NoComment.Length - 2)
    }
    return $NoComment
  }

  $ParseInlineFlowMap = {
    param ([string]$FlowBody)
    $Map = @{}
    foreach ($Pair in ($FlowBody -split ',')) {
      if ($Pair -match '^\s*([A-Za-z0-9_]+)\s*:\s*(.+?)\s*$') {
        $Map[$Matches[1]] = (& $CleanYamlScalar $Matches[2])
      }
    }
    return $Map
  }

  $ApplyConfigMap = {
    param ([Collections.IDictionary]$Cfg)
    if ($null -eq $Cfg) { return }
    if ($Cfg.Contains('HistoryFullRuns') -and $null -ne $Cfg['HistoryFullRuns']) {
      $V = [int]$Cfg['HistoryFullRuns']
      if ($V -ge 1 -and $V -le 1000) { $Config.HistoryFullRuns = $V }
    }
    if ($Cfg.Contains('HistoryCompactRuns') -and $null -ne $Cfg['HistoryCompactRuns']) {
      $V = [int]$Cfg['HistoryCompactRuns']
      if ($V -ge 1 -and $V -le 5000) { $Config.HistoryCompactRuns = $V }
    }
    if ($Cfg.Contains('HistoryMaxAgeDays') -and $null -ne $Cfg['HistoryMaxAgeDays']) {
      $V = [int]$Cfg['HistoryMaxAgeDays']
      if ($V -ge 1 -and $V -le 365) { $Config.HistoryMaxAgeDays = $V }
    }
    if ($Cfg.Contains('HistoryMaxTotalBytes') -and $null -ne $Cfg['HistoryMaxTotalBytes']) {
      $V = [long]$Cfg['HistoryMaxTotalBytes']
      if ($V -ge 65536 -and $V -le 1073741824) { $Config.HistoryMaxTotalBytes = $V }
    }
    if ($Cfg.Contains('OutputSubdirectory') -and -not [string]::IsNullOrWhiteSpace([string]$Cfg['OutputSubdirectory'])) {
      $Sub = [string]$Cfg['OutputSubdirectory']
      if (-not [IO.Path]::IsPathRooted($Sub) -and $Sub -notmatch '(^|[\\/])\.\.($|[\\/])' -and $Sub -cmatch '\A[A-Za-z0-9._-]+(?:[/\\][A-Za-z0-9._-]+)*\z') {
        $Config.OutputSubdirectory = $Sub
      }
    }
  }

  $WalkPreset = $null
  $WalkPreset = {
    param ([string]$FilePath)
    $Full = [IO.Path]::GetFullPath($FilePath)
    if (-not $Visited.Add($Full) -or -not (Test-Path -LiteralPath $Full -PathType Leaf)) { return }
    $RawText = [IO.File]::ReadAllText($Full, $Utf8NoBom)
    $PresetDir = Split-Path -Path $Full -Parent

    if ($HasYamlCmd) {
      try {
        $Docs = ConvertFrom-Yaml -Yaml $RawText -Ordered -ErrorAction Stop
        foreach ($Row in @($Docs)) {
          if ($Row -isnot [Collections.IDictionary]) { continue }
          $RowName = if ($Row.Contains('name')) { [string]$Row['name'] } else { '' }
          $RowId = if ($Row.Contains('id')) { [string]$Row['id'] } else { '' }
          $Cfg = if ($Row.Contains('config') -and $Row['config'] -is [Collections.IDictionary]) { $Row['config'] } else { $null }
          if ($RowName -ceq 'core:include' -and $Cfg -and $Cfg.Contains('path')) {
            $IncRel = [string]$Cfg['path']
            if (-not [string]::IsNullOrWhiteSpace($IncRel)) {
              $IncPath = if ([IO.Path]::IsPathRooted($IncRel)) { $IncRel } else { Join-Path $PresetDir $IncRel }
              & $WalkPreset $IncPath
            }
          } elseif (($RowId -ceq 'Host.StatusReport' -or $RowName -ceq 'Host.StatusReport') -and $Cfg) {
            & $ApplyConfigMap $Cfg
          }
        }
        return
      } catch {
        Write-Warning "Failed to parse preset '$Full' via ConvertFrom-Yaml: $($_.Exception.Message)"
      }
    }

    # Zero-dependency YAML fallback for minimal deploy runners without powershell-yaml.
    # Supports block mappings, inline comments, and flow-style row entries (- { id: ..., config: { ... } }).
    $State = @{ Id = ''; Name = ''; InConfig = $false; Cfg = @{} }
    $FlushItem = {
      if ($State.Name -ceq 'core:include' -and $State.Cfg.ContainsKey('path')) {
        $IncRel = [string]$State.Cfg['path']
        if (-not [string]::IsNullOrWhiteSpace($IncRel)) {
          $IncPath = if ([IO.Path]::IsPathRooted($IncRel)) { $IncRel } else { Join-Path $PresetDir $IncRel }
          & $WalkPreset $IncPath
        }
      } elseif (($State.Id -ceq 'Host.StatusReport' -or $State.Name -ceq 'Host.StatusReport') -and $State.Cfg.Count -gt 0) {
        & $ApplyConfigMap $State.Cfg
      }
      $State.Id = ''
      $State.Name = ''
      $State.InConfig = $false
      $State.Cfg = @{}
    }
    foreach ($Line in ($RawText -split '\r?\n')) {
      if ($Line -match '^\s*(#|$)') { continue }
      # Flow-style list item: - { id: Host.StatusReport, config: { HistoryFullRuns: 3 } }
      if ($Line -match '^-\s+\{(.+)\}\s*(?:#.*)?$') {
        & $FlushItem
        $Body = $Matches[1]
        if ($Body -match '(?:^|,)\s*id\s*:\s*([^,}]+)') { $State.Id = (& $CleanYamlScalar $Matches[1]) }
        if ($Body -match '(?:^|,)\s*name\s*:\s*([^,}]+)') { $State.Name = (& $CleanYamlScalar $Matches[1]) }
        if ($Body -match '(?:^|,)\s*config\s*:\s*\{([^}]*)\}') { $State.Cfg = (& $ParseInlineFlowMap $Matches[1]) }
        & $FlushItem
        continue
      }
      if ($Line -match '^-\s+([A-Za-z0-9_]+)\s*:\s*(.*)$') {
        & $FlushItem
        $K = $Matches[1]
        $V = (& $CleanYamlScalar $Matches[2])
        if ($K -ceq 'id') { $State.Id = $V }
        elseif ($K -ceq 'name') { $State.Name = $V }
      } elseif ($Line -match '^\s{2}([A-Za-z0-9_]+)\s*:\s*(.*)$') {
        $K = $Matches[1]
        $RawV = $Matches[2].Trim()
        if ($K -ceq 'id') { $State.Id = (& $CleanYamlScalar $RawV); $State.InConfig = $false }
        elseif ($K -ceq 'name') { $State.Name = (& $CleanYamlScalar $RawV); $State.InConfig = $false }
        elseif ($K -ceq 'config') {
          $State.InConfig = $true
          if ($RawV -match '^\{(.+)\}\s*(?:#.*)?$') {
            $State.Cfg = (& $ParseInlineFlowMap $Matches[1])
          }
        } else {
          $State.InConfig = $false
        }
      } elseif ($State.InConfig -and $Line -match '^\s{4,}([A-Za-z0-9_]+)\s*:\s*(.+?)\s*$') {
        $State.Cfg[$Matches[1]] = (& $CleanYamlScalar $Matches[2])
      }
    }
    & $FlushItem
  }

  & $WalkPreset $EntryPreset
  foreach ($PatchRel in @($ExplicitPatchPaths)) {
    if ([string]::IsNullOrWhiteSpace($PatchRel)) { continue }
    $PatchFull = if ([IO.Path]::IsPathRooted($PatchRel)) { $PatchRel } else { Join-Path $RootPath $PatchRel }
    & $WalkPreset $PatchFull
  }
  if ($Config.HistoryFullRuns -gt $Config.HistoryCompactRuns) {
    throw "Configured Host.StatusReport HistoryFullRuns ($($Config.HistoryFullRuns)) exceeds HistoryCompactRuns ($($Config.HistoryCompactRuns))."
  }
  return $Config
}

$ResolvedConfig = Resolve-StatusHistoryPresetConfig -RootPath $RepoRoot -DefaultValues $Defaults -ExplicitPresetPath $PresetPath -ExplicitPatchPaths $PatchPath -ForceFallback:$UseYamlFallback
if ($PrintOutputSubdirectory) {
  return [string]$ResolvedConfig.OutputSubdirectory
}

$EffectiveMaxFullRuns = if ($null -ne $MaxFullRuns) { [int]$MaxFullRuns } else { [int]$ResolvedConfig.HistoryFullRuns }
$EffectiveMaxCompactRuns = if ($null -ne $MaxCompactRuns) { [int]$MaxCompactRuns } else { [int]$ResolvedConfig.HistoryCompactRuns }
$EffectiveMaxAgeDays = if ($null -ne $MaxAgeDays) { [int]$MaxAgeDays } else { [int]$ResolvedConfig.HistoryMaxAgeDays }
$EffectiveMaxTotalBytes = if ($null -ne $MaxTotalBytes) { [long]$MaxTotalBytes } else { [long]$ResolvedConfig.HistoryMaxTotalBytes }

function Format-RedactedUriForLog {
  param ([Parameter(Mandatory)][uri]$Uri)
  return "$($Uri.Scheme)://$($Uri.Authority)$($Uri.AbsolutePath)"
}

function Test-AllowedSchemeForUri {
  param ([Parameter(Mandatory)][uri]$Uri)
  if ($Uri.Scheme -ceq 'https') { return $true }
  if ($AllowLoopbackHttp -and $Uri.Scheme -ceq 'http' -and ($Uri.Host -ieq '127.0.0.1' -or $Uri.Host -ieq 'localhost')) {
    return $true
  }
  return $false
}

function Test-OriginAllowed {
  param (
    [Parameter(Mandatory)][uri]$Uri,
    [Parameter(Mandatory)][string[]]$AllowedOrigins,
    [AllowNull()][string[]]$AllowedRedirectHostSuffixes
  )
  $Origin = "$($Uri.Scheme)://$($Uri.Authority)".ToLowerInvariant()
  foreach ($Allowed in $AllowedOrigins) {
    if ($Origin -ceq $Allowed.ToLowerInvariant()) { return $true }
  }
  if ($AllowedRedirectHostSuffixes) {
    $HostLower = $Uri.Host.ToLowerInvariant()
    foreach ($Suffix in $AllowedRedirectHostSuffixes) {
      $CleanSuffix = $Suffix.ToLowerInvariant()
      if ($HostLower -ceq $CleanSuffix.TrimStart('.') -or $HostLower.EndsWith($CleanSuffix, [StringComparison]::Ordinal)) {
        return $true
      }
    }
  }
  return $false
}

function Invoke-BoundedHttpGetResult {
  param (
    [Parameter(Mandatory)][uri]$Uri,
    [Parameter(Mandatory)][string[]]$AllowedOrigins,
    [AllowNull()][string[]]$AllowedRedirectHostSuffixes,
    [AllowNull()][hashtable]$Headers,
    [long]$MaxBytes = 16777216,
    [int]$TimeoutSeconds = 15
  )

  if (-not (Test-AllowedSchemeForUri -Uri $Uri)) {
    throw "Refusing non-HTTPS URL '$(Format-RedactedUriForLog -Uri $Uri)'."
  }
  $InitialOrigin = "$($Uri.Scheme)://$($Uri.Authority)".ToLowerInvariant()
  $Handler = [Net.Http.SocketsHttpHandler]::new()
  $Handler.AllowAutoRedirect = $false
  $Client = [Net.Http.HttpClient]::new($Handler)
  # Use CancellationTokenSource instead of HttpClient.Timeout so both header and body streaming are bounded.
  $Client.Timeout = [Threading.Timeout]::InfiniteTimeSpan
  $Cts = [Threading.CancellationTokenSource]::new([timespan]::FromSeconds($TimeoutSeconds))
  try {
    $CurrentUri = $Uri
    for ($Hop = 0; $Hop -le 4; $Hop++) {
      $SafeCurrent = Format-RedactedUriForLog -Uri $CurrentUri
      if (-not (Test-AllowedSchemeForUri -Uri $CurrentUri)) {
        throw "Refusing redirect to disallowed scheme '$($CurrentUri.Scheme)' at '$SafeCurrent'."
      }
      if (-not (Test-OriginAllowed -Uri $CurrentUri -AllowedOrigins $AllowedOrigins -AllowedRedirectHostSuffixes ($Hop -gt 0 ? $AllowedRedirectHostSuffixes : $null))) {
        throw "Refusing cross-origin request to '$($CurrentUri.Scheme)://$($CurrentUri.Authority)'."
      }
      $CurrentOrigin = "$($CurrentUri.Scheme)://$($CurrentUri.Authority)".ToLowerInvariant()
      $SameAsInitial = ($CurrentOrigin -ceq $InitialOrigin)

      $Req = [Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Get, $CurrentUri)
      $Req.Headers.UserAgent.ParseAdd('Dumplings-StatusHistory/1.0')
      if ($Headers) {
        foreach ($Key in $Headers.Keys) {
          if (-not $SameAsInitial -and $Key -ieq 'Authorization') { continue }
          $null = $Req.Headers.TryAddWithoutValidation($Key, [string]$Headers[$Key])
        }
      }
      $Resp = $Client.SendAsync($Req, [Net.Http.HttpCompletionOption]::ResponseHeadersRead, $Cts.Token).GetAwaiter().GetResult()
      try {
        $Code = [int]$Resp.StatusCode
        if ($Code -in 301, 302, 303, 307, 308 -and $null -ne $Resp.Headers.Location) {
          $Next = if ($Resp.Headers.Location.IsAbsoluteUri) { $Resp.Headers.Location } else { [uri]::new($CurrentUri, $Resp.Headers.Location) }
          $CurrentUri = $Next
          continue
        }
        if ($Code -eq 404) {
          return @{ Status = 'NotFound'; StatusCode = 404; Bytes = $null }
        }
        if (-not $Resp.IsSuccessStatusCode) {
          throw "HTTP $Code fetching '$SafeCurrent'."
        }
        if ($Resp.Content.Headers.ContentLength -and $Resp.Content.Headers.ContentLength -gt $MaxBytes) {
          throw "Response from '$SafeCurrent' exceeds maximum size ($MaxBytes bytes)."
        }
        $Stream = $Resp.Content.ReadAsStreamAsync($Cts.Token).GetAwaiter().GetResult()
        try {
          $Ms = [IO.MemoryStream]::new()
          try {
            $Buf = [byte[]]::new(8192)
            $Total = [long]0
            while ($true) {
              $Read = $Stream.ReadAsync($Buf, 0, $Buf.Length, $Cts.Token).GetAwaiter().GetResult()
              if ($Read -le 0) { break }
              $Total += $Read
              if ($Total -gt $MaxBytes) {
                throw "Stream from '$SafeCurrent' exceeded maximum size ($MaxBytes bytes)."
              }
              $Ms.Write($Buf, 0, $Read)
            }
            return @{ Status = 'Ok'; StatusCode = $Code; Bytes = [byte[]]$Ms.ToArray() }
          } finally { $Ms.Dispose() }
        } finally { $Stream.Dispose() }
      } finally { $Resp.Dispose(); $Req.Dispose() }
    }
    throw "Too many redirects fetching '$(Format-RedactedUriForLog -Uri $Uri)'."
  } finally {
    $Cts.Dispose()
    $Client.Dispose()
  }
}

function Get-ValidatedSnapshotMetadata {
  param ([Parameter(Mandatory)][string]$JsonText)
  $Parsed = ConvertFrom-Json -InputObject $JsonText -AsHashtable -DateKind String -NoEnumerate -ErrorAction Stop
  if ($Parsed -isnot [Collections.IDictionary]) { return $null }
  # Enforce full structural snapshot contract: generatedAt timestamp, tasks array, summary object.
  if (-not $Parsed.Contains('generatedAt') -or ($Parsed['generatedAt'] -isnot [string]) -or [string]::IsNullOrWhiteSpace($Parsed['generatedAt'])) { return $null }
  $TsUtc = [datetimeoffset]::MinValue
  $HasTimestamp = [datetimeoffset]::TryParse($Parsed['generatedAt'], [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal -bor [Globalization.DateTimeStyles]::AdjustToUniversal, [ref]$TsUtc)
  if (-not $HasTimestamp) { return $null }
  if (-not $Parsed.Contains('tasks') -or $null -eq $Parsed['tasks'] -or $Parsed['tasks'] -is [string] -or $Parsed['tasks'] -isnot [Collections.IList]) { return $null }
  foreach ($TaskEntry in $Parsed['tasks']) {
    if ($TaskEntry -isnot [Collections.IDictionary]) { return $null }
    if (-not $TaskEntry.Contains('name') -or ($TaskEntry['name'] -isnot [string]) -or [string]::IsNullOrWhiteSpace($TaskEntry['name'])) { return $null }
    if (-not $TaskEntry.Contains('state') -or ($TaskEntry['state'] -isnot [string]) -or [string]::IsNullOrWhiteSpace($TaskEntry['state'])) { return $null }
  }
  if (-not $Parsed.Contains('summary') -or $Parsed['summary'] -isnot [Collections.IDictionary]) { return $null }

  $Run = if ($Parsed.Contains('run') -and $Parsed['run'] -is [Collections.IDictionary]) { $Parsed['run'] } else { $null }
  $RunId = if ($Run -and $Run.Contains('runId')) { [string]$Run['runId'] } else { $null }
  $RunAttempt = if ($Run -and $Run.Contains('runAttempt')) { [string]$Run['runAttempt'] } else { $null }
  $RunRepo = if ($Run -and $Run.Contains('repository')) { [string]$Run['repository'] } else { $null }
  $RunKey = if ($Parsed.Contains('runKey') -and (Test-DumplingsStatusRunKey -RunKey ([string]$Parsed['runKey']))) { [string]$Parsed['runKey'] } else { $null }
  $Identity = if (-not [string]::IsNullOrWhiteSpace($RunId)) {
    $AttemptPart = if (-not [string]::IsNullOrWhiteSpace($RunAttempt)) { $RunAttempt } else { '1' }
    "run:${RunId}:a${AttemptPart}"
  } else {
    $null
  }
  return [pscustomobject]@{
    Parsed       = $Parsed
    RunKey       = $RunKey
    RunId        = $RunId
    RunAttempt   = $RunAttempt
    Repository   = $RunRepo
    Identity     = $Identity
    HasTimestamp = $true
    TimestampUtc = $TsUtc
  }
}

function Get-KnownSnapshotsState {
  param ([Parameter(Mandatory)][string]$RunsPath)
  $RunKeys = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
  $RunIdentities = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
  $AttemptsByRunId = [Collections.Generic.Dictionary[string, Collections.Generic.HashSet[int]]]::new([StringComparer]::Ordinal)

  foreach ($File in @(Get-ChildItem -LiteralPath $RunsPath -Filter '*.json' -File -ErrorAction SilentlyContinue)) {
    $Stem = [IO.Path]::GetFileNameWithoutExtension($File.Name)
    if (-not (Test-DumplingsStatusRunKey -RunKey $Stem)) { continue }
    try {
      $Meta = Get-ValidatedSnapshotMetadata -JsonText ([IO.File]::ReadAllText($File.FullName, $Utf8NoBom))
      if ($null -eq $Meta) { continue }
      $EffectiveKey = if ($Meta.RunKey) { $Meta.RunKey } else { $Stem }
      $null = $RunKeys.Add($EffectiveKey)
      $null = $RunKeys.Add($Stem)
      if ($Meta.Identity) { $null = $RunIdentities.Add($Meta.Identity) }
      if (-not [string]::IsNullOrWhiteSpace($Meta.RunId)) {
        $ParsedAttempt = 1
        if (-not [string]::IsNullOrWhiteSpace($Meta.RunAttempt)) { $null = [int]::TryParse($Meta.RunAttempt, [ref]$ParsedAttempt) }
        $AttemptSet = $null
        if (-not $AttemptsByRunId.TryGetValue($Meta.RunId, [ref]$AttemptSet)) {
          $AttemptSet = [Collections.Generic.HashSet[int]]::new()
          $AttemptsByRunId[$Meta.RunId] = $AttemptSet
        }
        $null = $AttemptSet.Add($ParsedAttempt)
      }
    } catch {
      Write-Warning "Ignoring invalid cached snapshot '$($File.Name)': $($_.Exception.Message)"
    }
  }

  return [pscustomobject]@{
    RunKeys         = $RunKeys
    RunIdentities   = $RunIdentities
    AttemptsByRunId = $AttemptsByRunId
  }
}

# Validate current status snapshot up front
if (-not (Test-Path -LiteralPath $CurrentStatusFile -PathType Leaf)) {
  throw "Current status file not found: $CurrentStatusFile"
}
$CurrentMeta = Get-ValidatedSnapshotMetadata -JsonText ([IO.File]::ReadAllText($CurrentStatusFile, $Utf8NoBom))
if ($null -eq $CurrentMeta) {
  throw "Current status file does not satisfy the status.json snapshot contract: $CurrentStatusFile"
}

$MaxAllowedFutureUtc = $EffectiveNowUtc.AddMinutes(10)
if ($CurrentMeta.TimestampUtc -gt $MaxAllowedFutureUtc) {
  throw "Current status file has implausible future timestamp '$($CurrentMeta.TimestampUtc.ToString('O'))' (max allowed '$($MaxAllowedFutureUtc.ToString('O'))')."
}

# Stage all recovery and merging in isolated temporary directories so an aborted
# fail-safe check never mutates HistoryCacheDirectory or OutputDirectory.
$TempRoot = Join-Path ([IO.Path]::GetTempPath()) ("dumplings-status-merge-" + [guid]::NewGuid().ToString('N'))
$TempWorkHistory = Join-Path $TempRoot 'work-history'
$TempWorkRuns = Join-Path $TempWorkHistory 'runs'
$TempOutDir = Join-Path $TempRoot 'pages-out'
$null = New-Item -Path $TempWorkRuns -ItemType Directory -Force

try {
  # Seed staging runs from existing HistoryCacheDirectory (validated non-future snapshots only)
  $CacheRunsDir = Join-Path $HistoryCacheDirectory 'runs'
  if (Test-Path -LiteralPath $CacheRunsDir -PathType Container) {
    foreach ($File in @(Get-ChildItem -LiteralPath $CacheRunsDir -Filter '*.json' -File -ErrorAction SilentlyContinue)) {
      $Stem = [IO.Path]::GetFileNameWithoutExtension($File.Name)
      if (-not (Test-DumplingsStatusRunKey -RunKey $Stem)) { continue }
      try {
        $Raw = [IO.File]::ReadAllText($File.FullName, $Utf8NoBom)
        $Meta = Get-ValidatedSnapshotMetadata -JsonText $Raw
        if ($null -ne $Meta -and $Meta.TimestampUtc -le $MaxAllowedFutureUtc) {
          [IO.File]::WriteAllText((Join-Path $TempWorkRuns $File.Name), $Raw, $Utf8NoBom)
        }
      } catch {
        Write-Warning "Skipping corrupt cached snapshot '$($File.Name)': $($_.Exception.Message)"
      }
    }
  }

  $Known = Get-KnownSnapshotsState -RunsPath $TempWorkRuns
  $CutoffUtc = $EffectiveNowUtc.AddDays(-$EffectiveMaxAgeDays)
  $ArtifactRecoveredCount = 0

  # Step 1: Reconcile missing snapshots from retained workflow artifacts via GitHub REST API
  if (-not $SkipArtifactRecovery -and -not [string]::IsNullOrWhiteSpace($Repository) -and -not [string]::IsNullOrWhiteSpace($GitHubToken)) {
    try {
      $ApiBaseUri = [uri]($GitHubApiBaseUrl.TrimEnd('/') + '/')
      $ApiOrigin = "$($ApiBaseUri.Scheme)://$($ApiBaseUri.Authority)"
      $ApiHeaders = @{
        Authorization          = "Bearer $GitHubToken"
        Accept                 = 'application/vnd.github+json'
        'X-GitHub-Api-Version' = '2022-11-28'
      }
      $ArtifactRedirectSuffixes = @('.blob.core.windows.net', '.actions.githubusercontent.com', '.githubusercontent.com')

      # Resolve trusted workflow_id and repository_id so unrelated workflows and fork runs are rejected.
      $ExpectedWorkflowId = $null
      $ExpectedRepoId = $null
      if (-not [string]::IsNullOrWhiteSpace($CurrentRunId)) {
        $RunUri = [uri]::new($ApiBaseUri, "repos/$Repository/actions/runs/$([Uri]::EscapeDataString($CurrentRunId))")
        $RunRes = Invoke-BoundedHttpGetResult -Uri $RunUri -AllowedOrigins @($ApiOrigin) -Headers $ApiHeaders -MaxBytes (2 * 1024 * 1024) -TimeoutSeconds $RequestTimeoutSeconds
        if ($RunRes.Status -ceq 'Ok' -and $RunRes.Bytes) {
          $RunObj = ConvertFrom-Json -InputObject ($Utf8NoBom.GetString($RunRes.Bytes)) -AsHashtable -DateKind String -NoEnumerate
          if ($RunObj -is [Collections.IDictionary]) {
            if ($RunObj.Contains('workflow_id') -and $null -ne $RunObj['workflow_id']) {
              $ExpectedWorkflowId = [long]$RunObj['workflow_id']
            }
            if ($RunObj.Contains('repository') -and $RunObj['repository'] -is [Collections.IDictionary] -and $RunObj['repository'].Contains('id')) {
              $ExpectedRepoId = [long]$RunObj['repository']['id']
            }
          }
        }
      } elseif (-not [string]::IsNullOrWhiteSpace($WorkflowName)) {
        $WfsUri = [uri]::new($ApiBaseUri, "repos/$Repository/actions/workflows?per_page=100")
        $WfsRes = Invoke-BoundedHttpGetResult -Uri $WfsUri -AllowedOrigins @($ApiOrigin) -Headers $ApiHeaders -MaxBytes (2 * 1024 * 1024) -TimeoutSeconds $RequestTimeoutSeconds
        if ($WfsRes.Status -ceq 'Ok' -and $WfsRes.Bytes) {
          $WfsObj = ConvertFrom-Json -InputObject ($Utf8NoBom.GetString($WfsRes.Bytes)) -AsHashtable -DateKind String -NoEnumerate
          if ($WfsObj -is [Collections.IDictionary] -and $WfsObj['workflows'] -is [Collections.IList]) {
            foreach ($Wf in $WfsObj['workflows']) {
              if ($Wf -is [Collections.IDictionary] -and [string]$Wf['name'] -ceq $WorkflowName -and $Wf.Contains('id')) {
                $ExpectedWorkflowId = [long]$Wf['id']
                break
              }
            }
          }
        }
      }

      if ($null -eq $ExpectedWorkflowId) {
        Write-Warning 'Skipping workflow artifact recovery because trusted workflow_id could not be resolved.'
      } else {
        # Build allowlist of trusted workflow runs for this workflow_id + branch + same repository.
        $TrustedRuns = [Collections.Generic.Dictionary[string, hashtable]]::new([StringComparer]::Ordinal)
        $BranchQuery = if (-not [string]::IsNullOrWhiteSpace($Branch)) { "&branch=$([Uri]::EscapeDataString($Branch))" } else { '' }
        for ($RunPage = 1; $RunPage -le 3; $RunPage++) {
          $RunsUri = [uri]::new($ApiBaseUri, "repos/$Repository/actions/workflows/${ExpectedWorkflowId}/runs?per_page=100&page=${RunPage}${BranchQuery}")
          $RunsRes = Invoke-BoundedHttpGetResult -Uri $RunsUri -AllowedOrigins @($ApiOrigin) -Headers $ApiHeaders -MaxBytes (8 * 1024 * 1024) -TimeoutSeconds $RequestTimeoutSeconds
          if ($RunsRes.Status -cne 'Ok' -or -not $RunsRes.Bytes) { break }
          $RunsObj = ConvertFrom-Json -InputObject ($Utf8NoBom.GetString($RunsRes.Bytes)) -AsHashtable -DateKind String -NoEnumerate
          if ($RunsObj -isnot [Collections.IDictionary] -or $RunsObj['workflow_runs'] -isnot [Collections.IList]) { break }
          $RunItems = $RunsObj['workflow_runs']
          if ($RunItems.Count -eq 0) { break }
          $OlderThanCutoff = $false
          foreach ($RunItem in $RunItems) {
            if ($RunItem -isnot [Collections.IDictionary]) { continue }
            $IdStr = [string]$RunItem['id']
            if ([string]::IsNullOrWhiteSpace($IdStr)) { continue }
            if ($null -eq $RunItem['workflow_id'] -or [long]$RunItem['workflow_id'] -ne $ExpectedWorkflowId) { continue }
            $RepoObj = $RunItem['repository']
            $HeadRepoObj = $RunItem['head_repository']
            if ($RepoObj -isnot [Collections.IDictionary] -or $HeadRepoObj -isnot [Collections.IDictionary]) { continue }
            if ($null -eq $RepoObj['id'] -or $null -eq $HeadRepoObj['id'] -or [long]$HeadRepoObj['id'] -ne [long]$RepoObj['id']) { continue }
            if ($null -ne $ExpectedRepoId -and [long]$RepoObj['id'] -ne $ExpectedRepoId) { continue }
            if (-not [string]::IsNullOrWhiteSpace($Branch) -and [string]$RunItem['head_branch'] -cne $Branch) { continue }
            $CreatedUtc = [datetimeoffset]::MinValue
            $HasRunCreated = [datetimeoffset]::TryParse([string]$RunItem['created_at'], [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal -bor [Globalization.DateTimeStyles]::AdjustToUniversal, [ref]$CreatedUtc)
            if (-not $HasRunCreated -or $CreatedUtc -gt $MaxAllowedFutureUtc) { continue }
            if ($CreatedUtc -lt $CutoffUtc) { $OlderThanCutoff = $true; continue }
            $MaxAttempt = 1
            if ($RunItem.Contains('run_attempt') -and $null -ne $RunItem['run_attempt']) {
              $null = [int]::TryParse([string]$RunItem['run_attempt'], [ref]$MaxAttempt)
            }
            $TrustedRuns[$IdStr] = @{
              MaxAttempt = [Math]::Max(1, $MaxAttempt)
              RepoId     = [long]$RepoObj['id']
              CreatedUtc = $CreatedUtc
            }
          }
          if ($OlderThanCutoff) { break }
        }

        $Page = 1
        $Scanned = 0
        $MaxArtifacts = $EffectiveMaxCompactRuns
        while ($Scanned -lt $MaxArtifacts -and $Page -le 5 -and $TrustedRuns.Count -gt 0) {
          $ListUri = [uri]::new($ApiBaseUri, "repos/$Repository/actions/artifacts?name=$([Uri]::EscapeDataString($ArtifactName))&per_page=100&page=$Page")
          $ListRes = Invoke-BoundedHttpGetResult -Uri $ListUri -AllowedOrigins @($ApiOrigin) -Headers $ApiHeaders -MaxBytes (8 * 1024 * 1024) -TimeoutSeconds $RequestTimeoutSeconds
          if ($ListRes.Status -cne 'Ok' -or -not $ListRes.Bytes) { break }
          $ListJson = ConvertFrom-Json -InputObject ($Utf8NoBom.GetString($ListRes.Bytes)) -AsHashtable -DateKind String -NoEnumerate
          if ($ListJson -isnot [Collections.IDictionary] -or $ListJson['artifacts'] -isnot [Collections.IList]) { break }
          $Artifacts = $ListJson['artifacts']
          if ($Artifacts.Count -eq 0) { break }

          foreach ($Art in $Artifacts) {
            if ($Scanned -ge $MaxArtifacts) { break }
            if ($Art -isnot [Collections.IDictionary]) { continue }
            if ($Art['expired'] -eq $true) { continue }
            $WfRun = $Art['workflow_run']
            if ($WfRun -isnot [Collections.IDictionary]) { continue }
            $ArtRunId = [string]$WfRun['id']
            if ([string]::IsNullOrWhiteSpace($ArtRunId) -or -not $TrustedRuns.ContainsKey($ArtRunId)) { continue }
            $Trusted = $TrustedRuns[$ArtRunId]
            if ($null -eq $WfRun['repository_id'] -or $null -eq $WfRun['head_repository_id']) { continue }
            if ([long]$WfRun['head_repository_id'] -ne [long]$WfRun['repository_id']) { continue }
            if ([long]$WfRun['repository_id'] -ne $Trusted.RepoId) { continue }
            if (-not [string]::IsNullOrWhiteSpace($Branch) -and [string]$WfRun['head_branch'] -cne $Branch) { continue }

            $ArtCreatedUtc = [datetimeoffset]::MinValue
            $HasArtCreated = [datetimeoffset]::TryParse([string]$Art['created_at'], [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal -bor [Globalization.DateTimeStyles]::AdjustToUniversal, [ref]$ArtCreatedUtc)
            if (-not $HasArtCreated -or $ArtCreatedUtc -lt $CutoffUtc -or $ArtCreatedUtc -gt $MaxAllowedFutureUtc) { continue }

            # Skip only when every attempt 1..MaxAttempt for this runId is already cached.
            $HaveAllAttempts = $false
            $CachedAttempts = $null
            if ($Known.AttemptsByRunId.TryGetValue($ArtRunId, [ref]$CachedAttempts)) {
              $HaveAllAttempts = $true
              for ($Att = 1; $Att -le $Trusted.MaxAttempt; $Att++) {
                if (-not $CachedAttempts.Contains($Att)) { $HaveAllAttempts = $false; break }
              }
            }
            if ($HaveAllAttempts) { continue }

            $ZipUrl = [string]$Art['archive_download_url']
            if ([string]::IsNullOrWhiteSpace($ZipUrl)) { continue }
            $ZipUri = [uri]$ZipUrl
            if ("$($ZipUri.Scheme)://$($ZipUri.Authority)".ToLowerInvariant() -cne $ApiOrigin.ToLowerInvariant()) { continue }

            $Scanned++
            try {
              $ZipRes = Invoke-BoundedHttpGetResult `
                -Uri $ZipUri `
                -AllowedOrigins @($ApiOrigin) `
                -AllowedRedirectHostSuffixes $ArtifactRedirectSuffixes `
                -Headers $ApiHeaders `
                -MaxBytes $MaxSingleSnapshotBytes `
                -TimeoutSeconds $DownloadTimeoutSeconds
              if ($ZipRes.Status -cne 'Ok' -or -not $ZipRes.Bytes) { continue }

              $Ms = [IO.MemoryStream]::new($ZipRes.Bytes)
              try {
                $Archive = [IO.Compression.ZipArchive]::new($Ms, [IO.Compression.ZipArchiveMode]::Read)
                try {
                  $StatusEntry = $Archive.Entries | Where-Object { $_.FullName -ieq 'status.json' } | Select-Object -First 1
                  if ($StatusEntry -and $StatusEntry.Length -le $MaxSingleSnapshotBytes) {
                    $EntryStream = $StatusEntry.Open()
                    try {
                      $EntryMs = [IO.MemoryStream]::new()
                      try {
                        $Buf = [byte[]]::new(8192)
                        $EntryTotal = [long]0
                        while (($Read = $EntryStream.Read($Buf, 0, $Buf.Length)) -gt 0) {
                          $EntryTotal += $Read
                          if ($EntryTotal -gt $MaxSingleSnapshotBytes) { throw 'Uncompressed status.json exceeds maximum snapshot size.' }
                          $EntryMs.Write($Buf, 0, $Read)
                        }
                        $StatusJson = $Utf8NoBom.GetString($EntryMs.ToArray())
                      } finally { $EntryMs.Dispose() }
                    } finally { $EntryStream.Dispose() }

                    $SnapMeta = Get-ValidatedSnapshotMetadata -JsonText $StatusJson
                    if ($null -eq $SnapMeta) { continue }
                    # Verify embedded identity and timestamp against trusted GitHub run/artifact provenance.
                    if ($SnapMeta.RunId -cne $ArtRunId) {
                      Write-Warning "Skipping artifact for run ${ArtRunId}: embedded runId '$($SnapMeta.RunId)' does not match trusted metadata."
                      continue
                    }
                    if ([string]::IsNullOrWhiteSpace($SnapMeta.Repository) -or $SnapMeta.Repository -ine $Repository) {
                      Write-Warning "Skipping artifact for run ${ArtRunId}: embedded repository '$($SnapMeta.Repository)' does not match '$Repository'."
                      continue
                    }
                    $AttemptStr = if (-not [string]::IsNullOrWhiteSpace($SnapMeta.RunAttempt)) { $SnapMeta.RunAttempt } else { '1' }
                    $AttemptNum = 0
                    if (-not [int]::TryParse($AttemptStr, [ref]$AttemptNum) -or $AttemptNum -lt 1 -or $AttemptNum -gt $Trusted.MaxAttempt) {
                      Write-Warning "Skipping artifact for run ${ArtRunId}: embedded runAttempt '$AttemptStr' is outside 1..$($Trusted.MaxAttempt)."
                      continue
                    }
                    if ($SnapMeta.TimestampUtc -lt $CutoffUtc -or
                      $SnapMeta.TimestampUtc -gt $MaxAllowedFutureUtc -or
                      $SnapMeta.TimestampUtc -lt $Trusted.CreatedUtc.AddMinutes(-10) -or
                      $SnapMeta.TimestampUtc -gt $ArtCreatedUtc.AddMinutes(10)) {
                      Write-Warning "Skipping artifact for run ${ArtRunId}: embedded timestamp '$($SnapMeta.TimestampUtc.ToString('O'))' is outside trusted run window."
                      continue
                    }

                    $Identity = "run:${ArtRunId}:a${AttemptNum}"
                    if ($Known.RunIdentities.Contains($Identity)) { continue }
                    $Key = if ($SnapMeta.RunKey) {
                      $SnapMeta.RunKey
                    } else {
                      New-DumplingsStatusRunKey -TimestampUtc $SnapMeta.TimestampUtc -RunId $ArtRunId -RunAttempt ([string]$AttemptNum)
                    }
                    if ($Known.RunKeys.Contains($Key)) { continue }

                    [IO.File]::WriteAllText((Join-Path $TempWorkRuns "${Key}.json"), $StatusJson, $Utf8NoBom)
                    $null = $Known.RunKeys.Add($Key)
                    $null = $Known.RunIdentities.Add($Identity)
                    $AttemptSet = $null
                    if (-not $Known.AttemptsByRunId.TryGetValue($ArtRunId, [ref]$AttemptSet)) {
                      $AttemptSet = [Collections.Generic.HashSet[int]]::new()
                      $Known.AttemptsByRunId[$ArtRunId] = $AttemptSet
                    }
                    $null = $AttemptSet.Add($AttemptNum)
                    $ArtifactRecoveredCount++
                  }
                } finally { $Archive.Dispose() }
              } finally { $Ms.Dispose() }
            } catch {
              Write-Warning "Skipping artifact for run ${ArtRunId}: $(Protect-DumplingsStatusText -Text $_.Exception.Message)"
            }
          }
          $Page++
        }
      }
    } catch {
      Write-Warning "Workflow artifact recovery encountered an error: $(Protect-DumplingsStatusText -Text $_.Exception.Message)"
    }
  }

  # Step 2: Bounded, origin-locked live-Pages recovery fallback + strict structural validation
  $LiveStatus = 'NotChecked'
  $LiveReportedRuns = 0
  $LiveOtherRunsCount = 0
  $LiveRecoveredCount = 0
  if (-not $SkipLivePagesRecovery -and -not [string]::IsNullOrWhiteSpace($LivePagesBaseUrl)) {
    try {
      $BaseUri = [uri]($LivePagesBaseUrl.TrimEnd('/') + '/')
      $ExpectedOrigin = "$($BaseUri.Scheme)://$($BaseUri.Authority)"
      $IndexUri = [uri]::new($BaseUri, 'history/index.json')
      $IdxRes = Invoke-BoundedHttpGetResult -Uri $IndexUri -AllowedOrigins @($ExpectedOrigin) -MaxBytes (8 * 1024 * 1024) -TimeoutSeconds $RequestTimeoutSeconds
      if ($IdxRes.Status -ceq 'NotFound') {
        $LiveStatus = 'NotFound'
      } elseif ($IdxRes.Status -ceq 'Ok' -and $IdxRes.Bytes) {
        $LiveIndex = ConvertFrom-Json -InputObject ($Utf8NoBom.GetString($IdxRes.Bytes)) -AsHashtable -DateKind String -NoEnumerate
        $IsValidLiveIndex = ($LiveIndex -is [Collections.IDictionary]) -and
          $LiveIndex.Contains('runs') -and
          ($null -ne $LiveIndex['runs']) -and
          ($LiveIndex['runs'] -isnot [string]) -and
          ($LiveIndex['runs'] -is [Collections.IList]) -and
          ($LiveIndex['runs'].Count -gt 0)
        if ($IsValidLiveIndex) {
          foreach ($CheckEntry in $LiveIndex['runs']) {
            if ($CheckEntry -isnot [Collections.IDictionary] -or -not (Test-DumplingsStatusRunKey -RunKey ([string]$CheckEntry['runKey']))) {
              $IsValidLiveIndex = $false
              break
            }
          }
        }
        if ($IsValidLiveIndex) {
          $LiveStatus = 'Found'
          $LiveRuns = $LiveIndex['runs']
          $LiveReportedRuns = $LiveRuns.Count
          $TotalDownloaded = [long]0
          foreach ($Meta in $LiveRuns) {
            $Rk = [string]$Meta['runKey']
            $MetaRun = if ($Meta.Contains('run') -and $Meta['run'] -is [Collections.IDictionary]) { $Meta['run'] } else { $null }
            $MetaRunId = if ($MetaRun -and $MetaRun.Contains('runId')) { [string]$MetaRun['runId'] } else { $null }
            $MetaAttempt = if ($MetaRun -and $MetaRun.Contains('runAttempt') -and -not [string]::IsNullOrWhiteSpace([string]$MetaRun['runAttempt'])) { [string]$MetaRun['runAttempt'] } else { '1' }
            $MetaIdentity = if (-not [string]::IsNullOrWhiteSpace($MetaRunId)) { "run:${MetaRunId}:a${MetaAttempt}" } else { $null }

            $IsSameAsCurrent = ($CurrentMeta.RunKey -and $Rk -ieq $CurrentMeta.RunKey) -or ($CurrentMeta.Identity -and $MetaIdentity -ceq $CurrentMeta.Identity)
            if (-not $IsSameAsCurrent) {
              $MetaTs = [datetimeoffset]::MinValue
              $IsWithinWindow = $true
              if ($Meta.Contains('generatedAt') -and [datetimeoffset]::TryParse([string]$Meta['generatedAt'], [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal -bor [Globalization.DateTimeStyles]::AdjustToUniversal, [ref]$MetaTs)) {
                $IsWithinWindow = ($MetaTs -ge $CutoffUtc -and $MetaTs -le $MaxAllowedFutureUtc)
              }
              if ($IsWithinWindow) { $LiveOtherRunsCount++ }
            }

            if ($Known.RunKeys.Contains($Rk) -or ($MetaIdentity -and $Known.RunIdentities.Contains($MetaIdentity))) { continue }
            if ($TotalDownloaded -ge $EffectiveMaxTotalBytes) { break }
            $RunUri = [uri]::new($BaseUri, "history/runs/$([Uri]::EscapeDataString($Rk)).json")
            try {
              $RunRes = Invoke-BoundedHttpGetResult -Uri $RunUri -AllowedOrigins @($ExpectedOrigin) -MaxBytes $MaxSingleSnapshotBytes -TimeoutSeconds $DownloadTimeoutSeconds
              if ($RunRes.Status -cne 'Ok' -or -not $RunRes.Bytes) { continue }
              $ExpectedHash = if ($Meta.Contains('sha256')) { [string]$Meta['sha256'] } else { $null }
              if (-not [string]::IsNullOrWhiteSpace($ExpectedHash)) {
                $ActualHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($RunRes.Bytes)).ToLowerInvariant()
                if ($ActualHash -cne $ExpectedHash.ToLowerInvariant()) {
                  Write-Warning "SHA-256 mismatch recovering live snapshot '$Rk'; skipping."
                  continue
                }
              }
              $RecoveredJson = $Utf8NoBom.GetString($RunRes.Bytes)
              $RecoveredMeta = Get-ValidatedSnapshotMetadata -JsonText $RecoveredJson
              if ($null -eq $RecoveredMeta -or $RecoveredMeta.TimestampUtc -gt $MaxAllowedFutureUtc) {
                Write-Warning "Recovered live snapshot '$Rk' failed structural or timestamp validation; skipping."
                continue
              }
              $TotalDownloaded += $RunRes.Bytes.Length
              [IO.File]::WriteAllBytes((Join-Path $TempWorkRuns "${Rk}.json"), $RunRes.Bytes)
              $null = $Known.RunKeys.Add($Rk)
              if ($RecoveredMeta.Identity) { $null = $Known.RunIdentities.Add($RecoveredMeta.Identity) }
              $LiveRecoveredCount++
            } catch {
              Write-Warning "Failed recovering live snapshot '$Rk': $(Protect-DumplingsStatusText -Text $_.Exception.Message)"
            }
          }
        } else {
          $LiveStatus = 'Error'
          Write-Warning 'Live Pages history/index.json failed structural validation (requires non-empty runs array with valid runKey entries).'
        }
      } else {
        $LiveStatus = 'Error'
      }
    } catch {
      $LiveStatus = 'Error'
      Write-Warning "Live Pages recovery check failed: $(Protect-DumplingsStatusText -Text $_.Exception.Message)"
    }
  }

  # Step 3: Merge into isolated staging output directory first, then enforce post-merge fail-safe guard
  $Result = Merge-DumplingsStatusHistory `
    -CurrentStatusFile $CurrentStatusFile `
    -HistoryDirectory $TempWorkHistory `
    -OutputDirectory $TempOutDir `
    -MaxFullRuns $EffectiveMaxFullRuns `
    -MaxCompactRuns $EffectiveMaxCompactRuns `
    -MaxAgeDays $EffectiveMaxAgeDays `
    -MaxTotalBytes $EffectiveMaxTotalBytes `
    -NowUtc $EffectiveNowUtc

  $PriorRetainedCount = @($Result.RetainedRunKeys | Where-Object { $_ -cne $Result.CurrentRunKey }).Count
  $IntentionalSingleRunPolicy = ($EffectiveMaxCompactRuns -le 1) -or ($Result.ValidPriorSnapshotsLoaded -gt 0 -and $Result.PrunedByPolicyCount -gt 0)
  if (-not $IntentionalSingleRunPolicy) {
    if ($LiveStatus -ceq 'Found' -and $LiveOtherRunsCount -gt 0 -and $PriorRetainedCount -eq 0) {
      throw "Live Pages reports $LiveOtherRunsCount non-expired prior run(s) ($LiveReportedRuns total), but final merged history retained 0 prior runs. Aborting deployment to preserve existing published history."
    }
    if ($LiveStatus -ceq 'Error' -and $PriorRetainedCount -eq 0) {
      throw "Live Pages history check failed or returned malformed index while final merged history retained 0 prior runs (cannot confirm first deployment). Aborting deployment to preserve any existing published history."
    }
  }

  Write-Host "Status history recovery summary: validOnDisk=$($Known.RunKeys.Count) (artifactsRecovered=$ArtifactRecoveredCount, liveRecovered=$LiveRecoveredCount, liveStatus=$LiveStatus, liveReported=$LiveReportedRuns, priorRetained=$PriorRetainedCount, prunedByPolicy=$($Result.PrunedByPolicyCount))"

  # Step 4: Commit verified staging output into OutputDirectory and HistoryCacheDirectory
  $OutFull = (New-Item -Path $OutputDirectory -ItemType Directory -Force).FullName
  $OutHistory = Join-Path $OutFull 'history'
  if (Test-Path -LiteralPath $OutHistory) { Remove-Item -LiteralPath $OutHistory -Recurse -Force }
  Copy-Item -LiteralPath (Join-Path $TempOutDir 'history') -Destination $OutHistory -Recurse -Force
  Copy-Item -LiteralPath (Join-Path $TempOutDir 'status.json') -Destination (Join-Path $OutFull 'status.json') -Force
  if (Test-Path -LiteralPath (Join-Path $TempOutDir 'index.html')) {
    Copy-Item -LiteralPath (Join-Path $TempOutDir 'index.html') -Destination (Join-Path $OutFull 'index.html') -Force
  }

  $WorkHistoryDir = (New-Item -Path $HistoryCacheDirectory -ItemType Directory -Force).FullName
  $WorkRunsDir = Join-Path $WorkHistoryDir 'runs'
  if (Test-Path -LiteralPath $WorkRunsDir) { Remove-Item -LiteralPath $WorkRunsDir -Recurse -Force }
  Copy-Item -LiteralPath (Join-Path $TempOutDir 'history/runs') -Destination $WorkRunsDir -Recurse -Force
  Copy-Item -LiteralPath (Join-Path $TempOutDir 'history/index.json') -Destination (Join-Path $WorkHistoryDir 'index.json') -Force
  Copy-Item -LiteralPath (Join-Path $TempOutDir 'history/failures.json') -Destination (Join-Path $WorkHistoryDir 'failures.json') -Force

  Write-Host "Merged status history: latest=$($Result.LatestRunKey) retained=$($Result.RetainedRuns) (full=$($Result.FullRuns), compact=$($Result.CompactRuns)) totalBytes=$($Result.TotalBytes)"
} finally {
  if (Test-Path -LiteralPath $TempRoot) {
    Remove-Item -LiteralPath $TempRoot -Recurse -Force -ErrorAction SilentlyContinue
  }
}
