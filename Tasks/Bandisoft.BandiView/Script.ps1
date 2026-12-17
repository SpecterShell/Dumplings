param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://ver.bandi.so/bandiview/versioninfo.ini' | ConvertFrom-Ini

# Version
$Context.CurrentState.Version = $Object1.Version.BuildNoCur

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.'DOWNLOAD.X64'.URL1 | Split-Uri -LeftPart Path
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Object1.'DOWNLOAD.A64'.URL1 | Split-Uri -LeftPart Path
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck -AllowRollback
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromExe

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://www.bandisoft.com/bandiview/history/' | ConvertFrom-Html

    $ReleaseNotesNode = $Object2.SelectSingleNode("//div[@class='row' and contains(./*[@class='cell1'], 'v$($TaskUpdate.CandidateState.RealVersion)')]")
    if ($ReleaseNotesNode) {
      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match($ReleaseNotesNode.SelectSingleNode('./*[@class="cell2"]').InnerText, '([a-zA-Z]+\W+\d{1,2}\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode.SelectSingleNode('./*[@class="cell3"]') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
