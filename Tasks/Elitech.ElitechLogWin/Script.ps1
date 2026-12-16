param($Context)

$ExportElitechLogWin = Get-DumplingsTaskExport -From '#Elitech.ElitechLogWin' -Key 'ElitechLogWin'

$Object1 = curl -fsSLA $DumplingsInternetExplorerUserAgent 'https://www.elitechus.com/pages/softwares' | Join-String -Separator "`n" | ConvertFrom-Html
$Object2 = $Object1.SelectSingleNode('//div[contains(./h3, "ElitechLog(Win)")]')

# Version
$Context.CurrentState.Version = [regex]::Match($Object2.SelectSingleNode('./h3').InnerText, '(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object2.Attributes['data-href'].Value
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    if (($null -ne $ExportElitechLogWin) -and $ExportElitechLogWin.Contains($TaskUpdate.CandidateState.Version)) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ExportElitechLogWin[$TaskUpdate.CandidateState.Version].ReleaseNotesEN
      }
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ExportElitechLogWin[$TaskUpdate.CandidateState.Version].ReleaseNotesCN
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) and ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
