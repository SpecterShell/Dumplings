param($Context)

$ExportRevopointDownloadPage = Get-DumplingsTaskExport -From '#Revopoint' -Key 'RevopointDownloadPage' | ConvertFrom-Html
$ExportRevoScan6 = Get-DumplingsTaskExport -From '#Revopoint.RevoScan.6' -Key 'RevoScan6'

$Object1 = $ExportRevopointDownloadPage
$Object2 = $Object1.SelectSingleNode('//*[@id="rs6"]//div[@class="SDNI__os-list"]/div[@data-os="win"]')

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object2.SelectSingleNode('.//a[contains(@href, ".exe")]').Attributes['href'].Value
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+){2,})').Groups[1].Value
$ShortVersion = $Context.CurrentState.Version.Split('.')[0..2] -join '.'

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match($Object2.SelectSingleNode('.//*[contains(@class, "SDNI__os-name-updated-time")]').InnerText, '(\d{1,2}\W+[a-zA-Z]+\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'

    if (($null -ne $ExportRevoScan6) -and $ExportRevoScan6.Contains($ShortVersion)) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ExportRevoScan6[$ShortVersion].ReleaseNotes
      }
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ExportRevoScan6[$ShortVersion].ReleaseNotesCN
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) and ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
