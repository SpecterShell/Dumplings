param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://joyedit.jd.com/api/v1/saas/desktop/update/v1/policy?channel=stable&platform=win32&arch=x64'

# Version
$Context.CurrentState.Version = $Object1.data.latestVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.data.assets.Where({ $_.packageType -eq 'nsis' }, 'First')[0].fileUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.data.assets.Where({ $_.packageType -eq 'nsis' }, 'First')[0].createTime.ToUniversalTime()

    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.data.releaseNotes | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
