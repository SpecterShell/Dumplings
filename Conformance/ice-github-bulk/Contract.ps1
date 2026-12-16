#Requires -Version 7.6
# SPDX-License-Identifier: MIT

function Get-GitHubIceTail ($Locale, [bool]$DefaultUrlLocale, [switch]$Migrated, [switch]$DeclaredSource, [switch]$LeadingNotesComment) {
  $open = @'
$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.published_at.ToUniversalTime()

'@
  $notes = @'
    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      # ReleaseNotes (__LOCALE__)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = '__LOCALE__'
        Key    = 'ReleaseNotes'
        Value  = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (__LOCALE__) for version $($Context.CurrentState.Version)"
    }

'@
  $url = if ($DefaultUrlLocale) {
    @'
    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $Object1.html_url
    }
'@
  } else {
    @'
    # ReleaseNotesUrl (__LOCALE__)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = '__LOCALE__'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.html_url
    }
'@
  }
  $catch = @'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
'@
  $register = @'

  $null = Register-DumplingsTaskIce -Context $Context -GitHubRelease $Object1
'@
  $close = @'
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
'@
  $parts = @(
    $open
    if (!$Migrated) { $notes }
    elseif ($DeclaredSource) { "    $($register.TrimStart())`n" }
    $url
    $catch
    if ($Migrated -and !$DeclaredSource) { $register }
    $close
  )
  $tail = ($parts -join "`n").Replace('__LOCALE__', $Locale).ReplaceLineEndings("`n").TrimEnd()
  if ($LeadingNotesComment -and !$Migrated) {
    $condition = '    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {'
    $tail = $tail.Replace("$condition`n      # ReleaseNotes ($Locale)", "    # ReleaseNotes ($Locale)`n$condition")
  }
  if ($DeclaredSource) {
    $tail = $tail.Replace('$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck', '$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState')
    $tail = $tail.Replace('-Update $TaskUpdate -CurrentState $Context.CurrentState', '-Update $Update').Replace('$TaskUpdate.NeedsMetadata', '$Update.NeedsMetadata')
    $tail = $tail.Replace('$Context.CurrentState.ReleaseTime', '$Update.CandidateState.ReleaseTime').Replace('$Context.CurrentState.Locale', '$Update.CandidateState.Locale')
    $tail = $tail.Replace('$($Context.CurrentState.Version)', '$($Update.CandidateState.Version)').Replace('-GitHubRelease $Object1', '-GitHubRelease $Object1 -CurrentState $Update.CandidateState')
  } elseif ($Migrated) {
    $tail = $tail.Replace('-Update $TaskUpdate -CurrentState $Context.CurrentState', '-Update $TaskUpdate')
    $tail = $tail.Replace('$Context.CurrentState.ReleaseTime', '$TaskUpdate.CandidateState.ReleaseTime').Replace('$Context.CurrentState.Locale', '$TaskUpdate.CandidateState.Locale')
    $tail = $tail.Replace('$($Context.CurrentState.Version)', '$($TaskUpdate.CandidateState.Version)').Replace('-GitHubRelease $Object1', '-GitHubRelease $Object1 -CurrentState $TaskUpdate.CandidateState')
  }
  return $tail
}

function Get-GitHubIceLegacyConfig ($Task, $Repository, [switch]$DeclaredSource, [switch]$Skip) {
  $config = "Type: PackageTask`nWinGetIdentifier: $Task`n"
  if ($DeclaredSource) {
    $config += "Source:`n  Provider: github-release`n  Options:`n    Repository: $Repository`n"
  }
  $skipText = $Skip ? 'true' : 'false'
  return $config + "Skip: $skipText`n"
}

function Get-GitHubIceConfig ($LegacyConfig, $Repository, $Locale, [string]$TagPrefix) {
  $config = $LegacyConfig + "StateFormat: 2`nIce:`n  Handler: GitHubReleaseBody`n  Repository: $Repository`n  Fields:`n  - ReleaseNotes`n  RetryRuns: 3`n  Locale: $Locale`n"
  if ($TagPrefix) { $config += "  TagPrefix: '$TagPrefix'`n" }
  return $config
}

function Get-GitHubIceSourceVersion ([string]$Tag, [string]$TagPrefix) {
  if (!$TagPrefix) { return $Tag -replace '^v' }
  if ($Tag.StartsWith($TagPrefix, [StringComparison]::Ordinal)) { return $Tag.Substring($TagPrefix.Length) }
}

function Get-GitHubIceTextHash ([string]$Text) {
  [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($Text.ReplaceLineEndings("`n").TrimEnd())))
}
