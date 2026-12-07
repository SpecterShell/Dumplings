param($Context)

$Object1 = Invoke-RestMethod -Uri "https://upgrade.pixpin.cn/api/check/1/$($Context.Status.Contains('New') ? '3.3.5.7' : $Context.LastState.Version)/windows/x64/cn/zh-cn/.exe"

if ($Object1.Count -eq 0) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# Version
$Context.CurrentState.Version = $Object1[0].version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1[0].direct_url.Where({ $_ -match 'download.pixpinapp.com' }, 'First')[0]
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'zh-CN'
  Architecture    = 'x64'
  InstallerUrl    = $Object1[0].direct_url.Where({ $_ -match 'down.pixpin.cn' }, 'First')[0]
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1[0].created_at | Get-Date | ConvertTo-UtcDateTime -Id 'UTC'

    # ReleaseNotes (zh-CN)
    $ReleaseNotesObject = $Object1[0].desc | Convert-MarkdownToHtml
    $ReleaseNotesTitleNode = $ReleaseNotesObject.SelectSingleNode("./h2[contains(text(), '$($TaskUpdate.CandidateState.Version.Split('.')[0..2] -join '.')')]")
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObject | Get-TextContent | Format-Text
      }
    }

    # ReleaseNotesUrl (zh-CN)
    # $TaskUpdate.CandidateState.Locale += [ordered]@{
    #   Locale = 'zh-CN'
    #   Key    = 'ReleaseNotesUrl'
    #   Value  = $Object1[0].desc_url
    # }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = Invoke-RestMethod -Uri "https://upgrade.pixpin.cn/api/check/1/$($Context.Status.Contains('New') ? '3.3.5.7' : $Context.LastState.Version)/windows/x64/cn/en-us/.exe"

    if ($Object2[0].version -eq $TaskUpdate.CandidateState.Version) {
      # ReleaseNotes (en-US)
      $ReleaseNotesENObject = $Object2[0].desc | Convert-MarkdownToHtml
      $ReleaseNotesENTitleNode = $ReleaseNotesENObject.SelectSingleNode("./h2[contains(text(), '$($TaskUpdate.CandidateState.Version.Split('.')[0..2] -join '.')')]")
      if ($ReleaseNotesENTitleNode) {
        $ReleaseNotesNodes = for ($Node = $ReleaseNotesENTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
        # ReleaseNotes (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
        }
      } else {
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesENObject | Get-TextContent | Format-Text
        }
      }

      # ReleaseNotesUrl (en-US)
      # $TaskUpdate.CandidateState.Locale += [ordered]@{
      #   Locale = 'en-US'
      #   Key    = 'ReleaseNotesUrl'
      #   Value  = $Object2[0].desc_url
      # }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
