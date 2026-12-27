param($Context)

$ExportAIMeetingManager = Get-DumplingsTaskExport -From '#Lenovo.AIMeetingManager' -Key 'AIMeetingManager'

Import-DumplingsPlugin 'Browser.Playwright'
$InstallerUrl = Use-PlaywrightPage -Stealth -Headless {
  param($Page)

  $null = Open-PlaywrightPage -Page $Page -Uri 'https://lva.lenovo.com.cn/'
  Invoke-PlaywrightJavaScript -Page $Page -Expression '() => downloadURl.amm'
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $InstallerUrl
}

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, '([\d\.]+)\.exe').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    if (($null -ne $ExportAIMeetingManager) -and $ExportAIMeetingManager.Contains($TaskUpdate.CandidateState.Version)) {
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ExportAIMeetingManager[$TaskUpdate.CandidateState.Version].ReleaseNotesCN
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
