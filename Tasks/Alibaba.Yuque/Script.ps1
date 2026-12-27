param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://app.nlark.com/yuque-desktop/v5/public/windows-stable.json'

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.files.Where({ $_.updateType -eq 'package' }, 'First')[0].url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.releaseNotes | Format-Text | ConvertTo-UnorderedList
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = 'https://www.yuque.com/yuque/yuque-desktop/'
    }

    Import-DumplingsPlugin 'Browser.Playwright'
    $Object2 = Use-PlaywrightPage -Stealth -Headless {
      param($Page)

      $null = Open-PlaywrightPage -Page $Page -Uri 'https://www.yuque.com/yuque/yuque-desktop/changelog'
      Invoke-PlaywrightJavaScript -Page $Page -Expression '() => window.appData'
    }
    $ReleaseNotesUrlObject = $Object2.book.toc.Where({ $_.title.Contains($TaskUpdate.CandidateState.Version) -or $_.title.Contains("$($TaskUpdate.CandidateState.Version.Split('.')[0..1] -join '.').x") }, 'First')
    if ($ReleaseNotesUrlObject) {
      # ReleaseNotesUrl
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = 'https://www.yuque.com/yuque/yuque-desktop/' + $ReleaseNotesUrlObject[0].url
      }

      # $Object3 = Invoke-RestMethod -Uri "https://www.yuque.com/api/docs/$($ReleaseNotesUrlObject.url)?book_id=$($Object2.doc.book_id)"
      # $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match(
      #   $Object3.data.description,
      #   '发布时间[:：]\s*(\d{4}\.\d{1,2}\.\d{1,2})'
      # ).Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotesUrl for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
