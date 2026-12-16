#Requires -Version 7.6
# SPDX-License-Identifier: MIT
<#
.SYNOPSIS
  Preview a task's Ice release-metadata extraction without running discovery, installer downloads, state writes, or submissions.
.DESCRIPTION
  Executes trusted task Ice handlers using Task.Commands' Invoke-DumplingsTaskIcePreview so handler dispatch,
  DependsOn validation, locale ordering, first-locale ReleaseTime ownership, and field parsing match production.
  The preview harness itself never runs Script.ps1, downloads installers, mutates State.yaml/Data.yaml, or submits PRs.
  Passing -Response performs cooperative replay for handlers that support pre-fetched responses; it does not sandbox
  arbitrary PowerShell code in custom Ice.ps1 scripts. Use -OfflineOnly to restrict execution strictly to the built-in
  GitHubReleaseBody handler with a supplied -Response.
.PARAMETER Name
  Task directory name under -TasksRoot (for example 'Postman.Postman'). Must be a single literal directory name
  without path separators, drive qualifiers, traversal segments, or symbolic link/junction reparse points.
.PARAMETER TaskPath
  Explicit filesystem path to a trusted task directory containing Config.yaml.
.PARAMETER TasksRoot
  Parent directory containing task folders when -Name is used. Defaults to <repo>/Tasks.
.PARAMETER PackageVersion
  Target WinGet PackageVersion to pass to the Ice handler. Defaults to RealVersion/Version from State.yaml, or '0.0.0-preview'.
.PARAMETER SourceVersion
  Target upstream SourceVersion to pass to the Ice handler. Defaults to State.yaml Version or PackageVersion.
.PARAMETER Locale
  Optional locale filter (validated against Ice.Locales when configured).
.PARAMETER Fields
  Optional subset of Ice fields to request (ReleaseNotes, ReleaseNotesUrl, ReleaseTime).
.PARAMETER Lookup
  Optional serializable lookup arguments passed to the Ice handler.
.PARAMETER Tag
  Optional convenience release tag placed into Lookup.Tag (used by GitHubReleaseBody or custom handlers).
.PARAMETER Response
  Optional pre-fetched response object for cooperative replay (required with -OfflineOnly).
.PARAMETER PreviewLength
  Maximum character length for ReleaseNotesPreview (default 400; never splits UTF-16 surrogate pairs).
.PARAMETER OfflineOnly
  Allow only the built-in GitHubReleaseBody handler with a supplied -Response; reject arbitrary Ice.ps1/TaskDependency scripts.
.PARAMETER NoPluginImport
  Skip importing Task.Commands/helper plugins via Import-DumplingsTestPlugins.ps1 (when already loaded by caller).
.PARAMETER AsJson
  Emit the preview summary as JSON.
#>
[CmdletBinding(DefaultParameterSetName = 'ByName')]
param (
  [Parameter(Mandatory, ParameterSetName = 'ByName', Position = 0)]
  [ValidateNotNullOrWhiteSpace()]
  [string]$Name,

  [Parameter(Mandatory, ParameterSetName = 'ByPath')]
  [ValidateNotNullOrWhiteSpace()]
  [string]$TaskPath,

  [Parameter(ParameterSetName = 'ByName')]
  [ValidateNotNullOrWhiteSpace()]
  [string]$TasksRoot = (Join-Path $PSScriptRoot '../../Tasks'),

  [string]$PackageVersion,
  [string]$SourceVersion,
  [string[]]$Locale,
  [string[]]$Fields,
  [Collections.IDictionary]$Lookup,
  [string]$Tag,
  $Response,

  [ValidateRange(0, 10000)]
  [int]$PreviewLength = 400,

  [switch]$OfflineOnly,
  [switch]$NoPluginImport,
  [switch]$AsJson
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-SafeTextPreview {
  param ([AllowNull()][string]$Text, [int]$MaxLength)
  if ([string]::IsNullOrEmpty($Text) -or $MaxLength -le 0) { return '' }
  if ($Text.Length -le $MaxLength) { return $Text }
  $Cut = $MaxLength
  if ($Cut -gt 0 -and [char]::IsHighSurrogate($Text[$Cut - 1])) {
    $Cut--
  }
  return ($Text.Substring(0, $Cut) + '...')
}

if ($PSCmdlet.ParameterSetName -eq 'ByName') {
  if ($Name -in '.', '..' -or $Name -match '[/\\:\p{Cc}]' -or $Name.Trim() -cne $Name -or $Name.EndsWith('.')) {
    throw "Invalid task name '$Name'. Supply a single literal task directory name without path separators or traversal."
  }
  $ResolvedRoot = [IO.Path]::GetFullPath($TasksRoot)
  if (-not (Test-Path -LiteralPath $ResolvedRoot -PathType Container)) {
    throw "Tasks root directory does not exist: $ResolvedRoot"
  }
  $CandidatePath = [IO.Path]::GetFullPath((Join-Path $ResolvedRoot $Name))
  $ExpectedParent = [IO.Path]::TrimEndingDirectorySeparator($ResolvedRoot)
  $ActualParent = [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetDirectoryName($CandidatePath))
  $Comparison = if ($IsWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
  if (-not [string]::Equals($ActualParent, $ExpectedParent, $Comparison)) {
    throw "Task name '$Name' resolved outside TasksRoot."
  }
  $ResolvedTaskPath = $CandidatePath
} else {
  $ResolvedTaskPath = [IO.Path]::GetFullPath($TaskPath)
}

if (-not (Test-Path -LiteralPath $ResolvedTaskPath -PathType Container)) {
  throw "Task directory does not exist: $ResolvedTaskPath"
}
$TaskDirItem = Get-Item -LiteralPath $ResolvedTaskPath -Force -ErrorAction Stop
if (($TaskDirItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
  throw "Task directory must not be a symbolic link or junction: $ResolvedTaskPath"
}
$ConfigPath = Join-Path $ResolvedTaskPath 'Config.yaml'
if (-not (Test-Path -LiteralPath $ConfigPath -PathType Leaf)) {
  throw "Task Config.yaml was not found: $ConfigPath"
}

Import-Module powershell-yaml -ErrorAction Stop
$Config = ConvertFrom-Yaml -Yaml (Get-Content -LiteralPath $ConfigPath -Raw -ErrorAction Stop) -Ordered -ErrorAction Stop
if ($Config -isnot [Collections.IDictionary]) {
  throw "Task Config.yaml must contain a YAML mapping: $ConfigPath"
}

$StateVersion = $null
$StateRealVersion = $null
# For StateFormat 2, prefer the latest numbered Log_<N>.yaml snapshot (even when WriteCheckpoint: false left State.yaml older).
$LatestLogFile = Get-ChildItem -LiteralPath $ResolvedTaskPath -Filter 'Log_*.yaml' -File -ErrorAction SilentlyContinue |
  ForEach-Object {
    if ($_.Name -cmatch '\ALog_([1-9][0-9]*)\.yaml\z') {
      [pscustomobject]@{ Num = [long]$Matches[1]; Path = $_.FullName }
    }
  } | Sort-Object Num -Descending | Select-Object -First 1
if ($null -ne $LatestLogFile) {
  try {
    $SnapDoc = ConvertFrom-Yaml -Yaml (Get-Content -LiteralPath $LatestLogFile.Path -Raw -ErrorAction Stop) -Ordered -ErrorAction Stop
    if ($SnapDoc -is [Collections.IDictionary]) {
      $SnapState = if ($SnapDoc.Contains('State') -and $SnapDoc['State'] -is [Collections.IDictionary]) { $SnapDoc['State'] } else { $SnapDoc }
      if ($SnapState.Contains('Version') -and -not [string]::IsNullOrWhiteSpace([string]$SnapState['Version'])) {
        $StateVersion = [string]$SnapState['Version']
      }
      if ($SnapState.Contains('RealVersion') -and -not [string]::IsNullOrWhiteSpace([string]$SnapState['RealVersion'])) {
        $StateRealVersion = [string]$SnapState['RealVersion']
      }
    }
  } catch { $null = $_ }
}
$StatePath = Join-Path $ResolvedTaskPath 'State.yaml'
if ((-not $StateVersion -or -not $StateRealVersion) -and (Test-Path -LiteralPath $StatePath -PathType Leaf)) {
  try {
    $StateDoc = ConvertFrom-Yaml -Yaml (Get-Content -LiteralPath $StatePath -Raw -ErrorAction Stop) -Ordered -ErrorAction Stop
    if ($StateDoc -is [Collections.IDictionary]) {
      if ($StateDoc.Contains('Comparison') -and $StateDoc['Comparison'] -is [Collections.IDictionary]) {
        $Comp = $StateDoc['Comparison']
        if (-not $StateVersion -and $Comp.Contains('Version') -and -not [string]::IsNullOrWhiteSpace([string]$Comp['Version'])) {
          $StateVersion = [string]$Comp['Version']
        }
        if (-not $StateRealVersion -and $Comp.Contains('RealVersion') -and -not [string]::IsNullOrWhiteSpace([string]$Comp['RealVersion'])) {
          $StateRealVersion = [string]$Comp['RealVersion']
        }
      }
      if (-not $StateVersion -and $StateDoc.Contains('Version') -and -not [string]::IsNullOrWhiteSpace([string]$StateDoc['Version'])) {
        $StateVersion = [string]$StateDoc['Version']
      }
      if (-not $StateRealVersion -and $StateDoc.Contains('RealVersion') -and -not [string]::IsNullOrWhiteSpace([string]$StateDoc['RealVersion'])) {
        $StateRealVersion = [string]$StateDoc['RealVersion']
      }
    }
  } catch { $null = $_ }
}

$EffectiveSourceVersion = if (-not [string]::IsNullOrWhiteSpace($SourceVersion)) {
  $SourceVersion
} elseif (-not [string]::IsNullOrWhiteSpace($PackageVersion)) {
  $PackageVersion
} elseif ($StateVersion) {
  $StateVersion
} else {
  '0.0.0-preview'
}

$EffectivePackageVersion = if (-not [string]::IsNullOrWhiteSpace($PackageVersion)) {
  $PackageVersion
} elseif ($StateRealVersion) {
  $StateRealVersion
} elseif ($StateVersion) {
  $StateVersion
} else {
  $EffectiveSourceVersion
}

if (-not $NoPluginImport -or -not (Get-Command -Name Invoke-DumplingsTaskIcePreview -ErrorAction Ignore)) {
  # Import-DumplingsTestPlugins.ps1 expects standard (non-strict) lookup for optional global runtime variables.
  Set-StrictMode -Off
  try {
    . (Join-Path $PSScriptRoot 'Import-DumplingsTestPlugins.ps1') -Plugin @('Task.Commands', 'Network.Web')
  } finally {
    Set-StrictMode -Version Latest
  }
}

$InvokeArgs = @{
  TaskPath       = $ResolvedTaskPath
  Config         = $Config
  PackageVersion = $EffectivePackageVersion
  SourceVersion  = $EffectiveSourceVersion
  OfflineOnly    = $OfflineOnly
}
if ($PSBoundParameters.ContainsKey('Locale') -and $Locale.Count) { $InvokeArgs.Locale = $Locale }
if ($PSBoundParameters.ContainsKey('Fields') -and $Fields.Count) { $InvokeArgs.Fields = $Fields }
if ($PSBoundParameters.ContainsKey('Lookup') -and $null -ne $Lookup) { $InvokeArgs.Lookup = $Lookup }
if ($PSBoundParameters.ContainsKey('Tag') -and -not [string]::IsNullOrWhiteSpace($Tag)) { $InvokeArgs.Tag = $Tag }
if ($PSBoundParameters.ContainsKey('Response')) { $InvokeArgs.Response = $Response }

$RawResults = Invoke-DumplingsTaskIcePreview @InvokeArgs
$WinGetReleaseNotesMax = 10000
$WinGetUrlMax = 2048

$LocaleReports = @(foreach ($Item in @($RawResults)) {
    $Found = $Item.Found
    $Notes = if ($Found -is [Collections.IDictionary] -and $Found.Contains('ReleaseNotes')) { [string]$Found['ReleaseNotes'] } else { $null }
    $NotesUrl = if ($Found -is [Collections.IDictionary] -and $Found.Contains('ReleaseNotesUrl')) { [string]$Found['ReleaseNotesUrl'] } else { $null }
    $RelTime = if ($Found -is [Collections.IDictionary] -and $Found.Contains('ReleaseTime')) { $Found['ReleaseTime'] } else { $null }
    $RelTimeIso = if ($RelTime -is [datetime]) { $RelTime.ToUniversalTime().ToString('o') } elseif ($null -ne $RelTime) { [string]$RelTime } else { $null }
    $NotesLen = if ($null -ne $Notes) { $Notes.Length } else { 0 }
    $UrlLen = if ($null -ne $NotesUrl) { $NotesUrl.Length } else { 0 }
    [pscustomobject][ordered]@{
      Locale                       = [string]$Item.Locale
      Handler                      = [string]$Item.Handler
      FieldsRequested              = [string[]]@($Item.FieldsRequested)
      FieldsExtracted              = [string[]]@($Found.Keys)
      MissingFields                = [string[]]@($Item.MissingFields)
      ReleaseNotesLength           = $NotesLen
      ReleaseNotesLimit            = $WinGetReleaseNotesMax
      ExceedsReleaseNotesLimit     = ($NotesLen -gt $WinGetReleaseNotesMax)
      ReleaseNotesUrl              = $NotesUrl
      ReleaseNotesUrlLength        = $UrlLen
      ReleaseNotesUrlLimit         = $WinGetUrlMax
      ExceedsReleaseNotesUrlLimit  = ($UrlLen -gt $WinGetUrlMax)
      ReleaseTime                  = $RelTimeIso
      ReleaseNotesPreview          = (Get-SafeTextPreview -Text $Notes -MaxLength $PreviewLength)
      Error                        = $Item.Error
    }
  })

$Summary = [pscustomobject][ordered]@{
  TaskName          = [IO.Path]::GetFileName($ResolvedTaskPath.TrimEnd('\', '/'))
  PackageIdentifier = (Get-PackageTaskIdentifier -Config $Config -Fallback ([IO.Path]::GetFileName($ResolvedTaskPath.TrimEnd('\', '/'))))
  PackageVersion    = $EffectivePackageVersion
  SourceVersion     = $EffectiveSourceVersion
  OfflineOnly       = [bool]$OfflineOnly
  Locales           = $LocaleReports
}

if ($AsJson) {
  $Summary | ConvertTo-Json -Depth 8
} else {
  $Summary
}
