param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.hwinfo.com/ver.txt' | Split-LineEndings

# Version
$Context.CurrentState.Version = $Object1[0]

# RealVersion
$Context.CurrentState.RealVersion = $Context.CurrentState.Version.Split('-')[0]

# Installer
# Sourceforge no longer updates, dAppCDN forbids automated downloading, and the official website is behind Cloudflare
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://www.sac.sk/download/utildiag/hwi_$($Context.CurrentState.RealVersion.Replace('.', ''))x.exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  # Verify the installer exists. Sometimes the version file is updated before the installer is uploaded.
  $null = Invoke-WebRequest -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl -Method Head

  try {
    $Object2 = curl -fsSLA $DumplingsInternetExplorerUserAgent 'https://www.hwinfo.com/version-history/' | Join-String -Separator "`n" | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//*[@id='tab3']//div[contains(@class, 'version-released') and contains(., 'v$($TaskUpdate.CandidateState.RealVersion)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectNodes('./following-sibling::node()') | Get-TextContent | Format-Text
      }

      # ReleaseTime
      $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match($ReleaseNotesTitleNode.InnerText, '([a-zA-Z]+\W+\d{1,2}\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) and ReleaseTime for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
