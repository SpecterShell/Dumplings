param($Context)

$Object1 = (Invoke-WebRequest -Uri 'https://download.qt.io/official_releases/qbs/').Content

# Version
$Context.CurrentState.Version = ([regex]::Matches($Object1, 'href="(\d+\.\d+\.\d+)/"') |
  ForEach-Object { [version]$_.Groups[1].Value } |
  Sort-Object -Descending |
  Select-Object -First 1).ToString()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = "https://download.qt.io/official_releases/qbs/$($Context.CurrentState.Version)/qbs-windows-x86_64-$($Context.CurrentState.Version).zip"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = Invoke-RestMethod -Uri "https://download.qt.io/official_releases/qbs/$($TaskUpdate.CandidateState.Version)/changes-$($TaskUpdate.CandidateState.Version).md"
    if (-not [string]::IsNullOrWhiteSpace($Object2)) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Object2 | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
    }

    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = "https://github.com/qbs/qbs/blob/v$($TaskUpdate.CandidateState.Version)/changelogs/changes-$($TaskUpdate.CandidateState.Version).md"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
