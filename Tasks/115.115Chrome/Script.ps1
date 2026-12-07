param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://appversion.115.com/1/web/1.0/api/chrome'

if ($Object1.data.win.version_code -ne $Object1.data.win64.version_code) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x86: $($Object1.data.win.version_code), x64: $($Object1.data.win64.version_code)"
  return
}

# Version
$Context.CurrentState.Version = $Object1.data.win64.version_code

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object1.data.win.version_url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.data.win64.version_url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.data.win.created_time | ConvertFrom-UnixTimeSeconds
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://115.com/115/T504444.html' | ConvertFrom-Html

    $ReleaseNotesUrlNode = $Object2.SelectSingleNode("//*[@id='js_content_box']/table/tbody/tr[contains(./td[@rowspan='1'][1]/p//text(), '115浏览器')]/td[@rowspan='1'][2]/p//a[contains(.//text(),'$($TaskUpdate.CandidateState.Version)')]")
    if ($ReleaseNotesUrlNode) {
      # ReleaseNotesUrl
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $ReleaseNotesUrl = $ReleaseNotesUrlNode.Attributes['href'].Value
      }

      $Object3 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

      $ReleaseNotesNode = $Object3.SelectSingleNode('//div[contains(@class, "esta-contents")]/div/div[last()]')
      if ($ReleaseNotesNode) {
        # ReleaseNotes (zh-CN)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = (($ReleaseNotesNode | Get-TextContent) -csplit '(?m)^-+$')[0] | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotesUrl and ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = 'https://115.com/115/T504444.html'
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = 'https://115.com/115/T504444.html'
    }
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
