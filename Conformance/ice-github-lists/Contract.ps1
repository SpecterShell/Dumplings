#Requires -Version 7.6
# SPDX-License-Identifier: MIT

. "$PSScriptRoot/../ice-github-next/Contract.ps1"

function Get-ReleaseListIceTail ($Fixture, [switch]$Migrated) {
  $tail = if ($Fixture.Custom) { $Fixture.LegacyTail }
  elseif ($Fixture.SplitUrl) { Get-AlternateGitHubIceTail 'en-US' }
  else { Get-GitHubIceTail $Fixture.Locale ([bool]$Fixture.DefaultUrl) }
  if (!$Migrated) { return $tail }
  $notes = if ($Fixture.Custom) {
    @'
    $null = Register-DumplingsTaskIce -Context $Context -Target @{
      PackageIdentifier = $Context.Config.WinGetIdentifier
      PackageVersion    = $Context.CurrentState.Version
      SourceVersion     = $Context.CurrentState.Version
      PackageLocale     = $Context.Config.Ice.Locale
    } -Lookup @{ Tag = $Object1.tag_name; ReleaseId = [string]$Object1.id } -Response $Object1
'@
  } else {
    '    $null = Register-DumplingsTaskIce -Context $Context -GitHubRelease $Object1'
  }
  $start = $tail.IndexOf('    if (-not [string]', [StringComparison]::Ordinal)
  $end = $tail.IndexOf('    # ReleaseNotesUrl', [StringComparison]::Ordinal)
  $result = $tail.Substring(0, $start) + $notes.ReplaceLineEndings("`n") + "`n`n" + $tail.Substring($end)
  $result = $result.Replace('-Update $TaskUpdate -CurrentState $Context.CurrentState', '-Update $TaskUpdate')
  $result = $result.Replace('$Context.CurrentState.ReleaseTime', '$TaskUpdate.CandidateState.ReleaseTime').Replace('$Context.CurrentState.Locale', '$TaskUpdate.CandidateState.Locale')
  $result = $result.Replace('$Context.CurrentState.Version', '$TaskUpdate.CandidateState.Version').Replace('-GitHubRelease $Object1', '-GitHubRelease $Object1 -CurrentState $TaskUpdate.CandidateState')
  return $result
}

function Get-ReleaseListIceConfig ($Fixture, [string]$Legacy) {
  if ($Fixture.Custom) { return $Legacy + "StateFormat: 2`nIce:`n  Fields:`n  - ReleaseNotes`n  RetryRuns: 3`n  Locale: $($Fixture.Locale)`n" }
  return Get-GitHubIceConfig $Legacy $Fixture.Repository $Fixture.Locale
}
