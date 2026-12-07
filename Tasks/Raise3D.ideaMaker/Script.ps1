param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://www.ideamaker.info/admin/ideamaker.php?hash=0&64bit=1' -UserAgent $DumplingsBrowserUserAgent

# Version
$Context.CurrentState.Version = "$($Object1.ideamaker.application.major).$($Object1.ideamaker.application.minor).$($Object1.ideamaker.application.revision).$($Object1.ideamaker.application.build)"

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "https://downcdn.raise3d.com/ideamaker/release/$($Object1.ideamaker.application.major).$($Object1.ideamaker.application.minor).$($Object1.ideamaker.application.revision)/install_ideaMaker_$($Context.CurrentState.Version).exe"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = New-TempFile
  curl -fsSLA $DumplingsInternetExplorerUserAgent -o $InstallerFile $TaskUpdate.CandidateState.Installer[0].InstallerUrl | Out-Host

  try {
    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $null
    }

    $ReleaseNotesObject = $Object1.ideamaker.application.releasenote.eng.'#cdata-section' | ConvertFrom-Html
    if ($ReleaseNotesUrlObject = $ReleaseNotesObject.SelectSingleNode("//a[contains(@href, 'https://www.raise3d.com/news/')]")) {
      # ReleaseNotesUrl (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesUrl = $ReleaseNotesUrlObject.Attributes['href'].Value
      }

      # Remove the link from the release notes
      $ReleaseNotesUrlObject.Remove()

      try {
        $Object2 = Invoke-WebRequest -Uri $ReleaseNotesUrl | ConvertFrom-Html
        # ReleaseTime
        $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match($Object2.SelectSingleNode('//p[contains(@class, "label-date")]').InnerText, '([a-zA-Z]+\W+\d{1,2}\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
      } catch {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($TaskUpdate.CandidateState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotesUrl (en-US) and ReleaseTime for version $($TaskUpdate.CandidateState.Version)"
    }

    try {
      $ReleaseNotesCNUrl = "https://www.raise3d.cn/news/ideamaker-$($Object1.ideamaker.application.major)-$($Object1.ideamaker.application.minor)-$($Object1.ideamaker.application.revision)-release-note/"
      $null = Invoke-WebRequest -Uri $ReleaseNotesCNUrl
      # ReleaseNotesUrl (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesCNUrl
      }
    } catch {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotesUrl (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }

    # ReleaseNotes (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotesObject | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
