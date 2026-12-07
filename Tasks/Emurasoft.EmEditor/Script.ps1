param($Context)

# x64
$Object1 = (Invoke-WebRequest -Uri 'https://updates.emeditor.com/emed64_updates5u.txt' | Read-ResponseContent | ConvertFrom-Ini).GetEnumerator().Where({ $_.Name.StartsWith('update64') }, 'First')[0].Value

# Version
$Context.CurrentState.Version = $Object1.Version

# RealVersion
$Context.CurrentState.RealVersion = $Object1.ProductVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.URL
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = [datetime]::ParseExact($Object1.ReleaseDate, 'dd/MM/yyyy', $null).Tostring('yyyy-MM-dd')
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $ReleaseNotesUrl = 'https://www.emeditor.com/blog/'
    }

    $Object2 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html

    if ($ReleaseNotesNode = $Object2.SelectSingleNode("//div[contains(@class, 'entry-content-wrapper') and contains(.//header[contains(@class, 'entry-content-header')], '$($TaskUpdate.CandidateState.RealVersion -replace '(\.0+)+$')')]")) {
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNode.SelectSingleNode('.//div[contains(@class, "entry-content")]') | Get-TextContent | Format-Text
      }
      # ReleaseNotesUrl (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = Join-Uri $ReleaseNotesUrl $ReleaseNotesNode.SelectSingleNode('.//header[contains(@class, "entry-content-header")]//a').Attributes['href'].Value
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) and ReleaseNotesUrl (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotesUrl (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = $ReleaseNotesUrlCN = 'https://zh-cn.emeditor.com/blog/'
    }

    $Object3 = Invoke-WebRequest -Uri $ReleaseNotesUrlCN | ConvertFrom-Html

    if ($ReleaseNotesCNNode = $Object3.SelectSingleNode("//div[contains(@class, 'entry-content-wrapper') and contains(.//header[contains(@class, 'entry-content-header')], '$($TaskUpdate.CandidateState.RealVersion -replace '(\.0+)+$')')]")) {
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesCNNode.SelectSingleNode("//div[contains(@class, 'entry-content-wrapper') and contains(.//header[contains(@class, 'entry-content-header')], '$($TaskUpdate.CandidateState.RealVersion -replace '(\.0+)+$')')]//div[contains(@class, 'entry-content')]") | Get-TextContent | Format-Text
      }
      # ReleaseNotesUrl (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotesUrl'
        Value  = Join-Uri $ReleaseNotesUrlCN $ReleaseNotesCNNode.SelectSingleNode('.//header[contains(@class, "entry-content-header")]//a').Attributes['href'].Value
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) and ReleaseNotesUrl (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
