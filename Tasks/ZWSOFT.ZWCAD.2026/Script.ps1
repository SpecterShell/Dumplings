param($Context)

$ExportZWSOFTApps = Get-DumplingsTaskExport -From '#ZWSOFT' -Key 'ZWSOFTApps'
$ExportZWCAD2026 = Get-DumplingsTaskExport -From '#ZWSOFT.ZWCAD.2026' -Key 'ZWCAD2026'

$Object1 = $ExportZWSOFTApps.data.Where({ $_.title.StartsWith('中望CAD 2026') }, 'First')[0]
$Object2 = Invoke-WebRequest -Uri $Object1.download[0].url

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri 'https://upgrade-online.zwsoft.cn' ([regex]::Match($Object2.Content, 'https://download\.zwsoft\.cn/\d+/[a-zA-Z0-9]+([^"]+)').Groups[1].Value)
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(?i)release(\d+(?:\.\d+)*)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.updateDate | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromExe

  try {
    if (($null -ne $ExportZWCAD2026) -and $ExportZWCAD2026.Contains($TaskUpdate.CandidateState.RealVersion)) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ExportZWCAD2026[$TaskUpdate.CandidateState.RealVersion].ReleaseNotesEN
      }
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ExportZWCAD2026[$TaskUpdate.CandidateState.RealVersion].ReleaseNotesCN
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) and ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
