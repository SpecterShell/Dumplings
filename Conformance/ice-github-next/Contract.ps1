#Requires -Version 7.4
# SPDX-License-Identifier: MIT

. "$PSScriptRoot/../ice-github-bulk/Contract.ps1"

function Get-AlternateGitHubIceTail ([string]$UrlLocale, [switch]$Migrated) {
  $tail = Get-GitHubIceTail 'zh-CN' $false
  $notesStart = $tail.IndexOf('    if (-not [string]', [StringComparison]::Ordinal)
  $urlStart = $tail.IndexOf('    # ReleaseNotesUrl', [StringComparison]::Ordinal)
  $catchStart = $tail.IndexOf('  } catch {', [StringComparison]::Ordinal)
  $notes = if ($Migrated) {
    '    $null = Register-DumplingsTaskIce -Context $Context -GitHubRelease $Object1'
  } else { $tail.Substring($notesStart, $urlStart - $notesStart).TrimEnd() }
  $url = $tail.Substring($urlStart, $catchStart - $urlStart).TrimEnd().Replace('zh-CN', $UrlLocale)
  $blocks = if ($UrlLocale -ceq 'zh-CN') { $url, $notes } else { $notes, $url }
  return $tail.Substring(0, $notesStart) + ($blocks -join "`n`n") + "`n" + $tail.Substring($catchStart)
}

function ConvertTo-AlternateGitHubIceInstallerFixture ($Entries, [switch]$Reference) {
  foreach ($entry in $Entries) {
    $row = [ordered]@{}
    $fields = if ($Reference) { 'NestedInstallerFiles' } else { 'InstallerUrl' }
    foreach ($key in @('Architecture', 'InstallerType', 'InstallerLocale', 'Scope', 'NestedInstallerType') + $fields) {
      if ($entry[$key]) { $row[$key] = $entry[$key] }
    }
    $row
  }
}
