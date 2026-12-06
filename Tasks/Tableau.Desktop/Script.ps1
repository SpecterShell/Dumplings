param($Context)

$UserAgent = 'libcurl-client'

$Object1 = Invoke-WebRequest -Uri 'https://www.tableau.com/support/releases/desktop/latest' -UserAgent $UserAgent
# ReleaseNotesUrl
$Context.CurrentState.Locale += [ordered]@{
  Key   = 'ReleaseNotesUrl'
  Value = $Object1.BaseResponse.RequestMessage.RequestUri.AbsoluteUri
}

$Object2 = $Object1 | ConvertFrom-Html
$Object3 = $Object2.SelectSingleNode('//script[@data-drupal-selector="drupal-settings-json"]').InnerText.Trim() | ConvertFrom-Json
$Object4 = Invoke-RestMethod -Uri $Object3.tableauReleaseDownloadLinks.url -UserAgent $UserAgent | Get-EmbeddedJson -StartsFrom 'jsonCallback(' | ConvertFrom-Json

# Version
$Context.CurrentState.Version = $Object4.release[0].version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object4.release[0].windows_desktop_installers[0].download_link
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object4.release[0].release_date | Get-Date -Format 'yyyy-MM-dd'

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object2.SelectNodes('//table[@class="table-list"]/tr/td[2]') | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl -UserAgent $UserAgent
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromExe

  try {
    $Object5 = Invoke-WebRequest -Uri 'https://www.tableau.com/zh-cn/support/releases/desktop/latest' -UserAgent $UserAgent
    # ReleaseNotesUrl (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object5.BaseResponse.RequestMessage.RequestUri.AbsoluteUri
    }

    $Object6 = $Object5 | ConvertFrom-Html
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object6.SelectNodes('//table[@class="table-list"]/tr/td[2]') | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
