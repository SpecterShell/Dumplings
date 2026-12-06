param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://download.qoder.com/qoderwake/channels/manifest.json'

# Version
$Context.CurrentState.Version = $Object1.latest

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $Object1.installers.Where({ $_.os -eq 'windows' -and $_.arch -eq 'amd64' }, 'First')[0].url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.published_at
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://docs.qoder.com/release-notes/qoderwake' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//div[@data-component-part='update-description' and contains(., 'QoderWake $($Context.CurrentState.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseNotes (en-US)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectSingleNode("ancestor::div[contains(@class, 'update')][1]//div[@data-component-part='update-content']") | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://docs.qoder.cn/product-overview/qoderwake-cn-update-log' | ConvertFrom-Html

    $ReleaseNotesCNTitleNode = $Object2.SelectSingleNode("//div[@data-component-part='update-description' and contains(., 'QoderWake $($Context.CurrentState.Version)')]")
    if ($ReleaseNotesCNTitleNode) {
      # ReleaseNotes (zh-CN)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesCNTitleNode.SelectSingleNode("ancestor::div[contains(@class, 'update')][1]//div[@data-component-part='update-content']") | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
