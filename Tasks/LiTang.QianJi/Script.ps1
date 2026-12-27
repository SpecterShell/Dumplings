param($Context)

# The feed is behind Cloudflare; the browser is needed to fetch it, and Chrome renders a
# JSON document inside HTML, so the detached text (not Content) is parsed
Import-DumplingsPlugin 'Browser.Playwright'
$Object1 = (Invoke-PlaywrightFetch -Uri 'https://upkit.qianji.app/qj.json' -Headless -Stealth -SolveCloudflare).Text | ConvertFrom-Json

# Version
$Context.CurrentState.Version = $Object1.windows.version.versionName

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.windows.version.downloadUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.windows.version.changeLogs | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromExe

  # $Object2 = Invoke-WebRequest -Uri 'https://docs.qianjiapp.com/change-log/change_log_pc.html' | ConvertFrom-Html

  # try {
  #   $ReleaseNotesNode = $Object2.SelectSingleNode("//*[@id='book-search-results']/div[1]/section/h2[contains(./text(), '$($TaskUpdate.CandidateState.Version)-$($Object1.versionCode)')]")
  #   if ($ReleaseNotesNode) {
  #     # ReleaseTime
  #     $TaskUpdate.CandidateState.ReleaseTime = $ReleaseNotesNode.SelectSingleNode('./following-sibling::p[1]').InnerText | Get-Date -Format 'yyyy-MM-dd'
  #   } else {
  #     Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($TaskUpdate.CandidateState.Version)"
  #   }
  # } catch {
  #   Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  # }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
