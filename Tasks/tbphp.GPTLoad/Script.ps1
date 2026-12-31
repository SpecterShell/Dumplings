param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/tbphp/gpt-load/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name -match 'setup' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $HrNode = $ReleaseNotesObject.SelectSingleNode('./hr')
      if ($HrNode) {
        $BeforeHr = for ($Node = $ReleaseNotesObject.FirstChild; $Node -and $Node -ne $HrNode; $Node = $Node.NextSibling) { $Node }
        $AfterHr = for ($Node = $HrNode.NextSibling; $Node; $Node = $Node.NextSibling) { $Node }
        $SharedTail = for ($Node = $HrNode.NextSibling; $Node; $Node = $Node.NextSibling) {
          if ($Node.Name -match '^h[1-6]$') {
            for ($TailNode = $Node; $TailNode; $TailNode = $TailNode.NextSibling) { $TailNode }
            break
          }
        }
        $BeforeText = $BeforeHr | Get-TextContent | Format-Text
        $AfterText = $AfterHr | Get-TextContent | Format-Text
        $TailText = $SharedTail | Get-TextContent | Format-Text
        $BeforeHasCjk = $BeforeText -match '[\u4E00-\u9FFF]'
        $AfterHasCjk = $AfterText -match '[\u4E00-\u9FFF]'
        if (-not $BeforeHasCjk -and $AfterHasCjk) {
          $EnNotes = if (-not [string]::IsNullOrWhiteSpace($TailText)) { "$BeforeText`n$TailText" | Format-Text } else { $BeforeText }
          # ReleaseNotes (en-US)
          $TaskUpdate.CandidateState.Locale += [ordered]@{
            Locale = 'en-US'
            Key    = 'ReleaseNotes'
            Value  = $EnNotes
          }
          # ReleaseNotes (zh-CN)
          $TaskUpdate.CandidateState.Locale += [ordered]@{
            Locale = 'zh-CN'
            Key    = 'ReleaseNotes'
            Value  = $AfterText
          }
        } else {
          # ReleaseNotes (zh-CN)
          $TaskUpdate.CandidateState.Locale += [ordered]@{
            Locale = 'zh-CN'
            Key    = 'ReleaseNotes'
            Value  = $ReleaseNotesObject | Get-TextContent | Format-Text
          }
        }
      } else {
        # ReleaseNotes (zh-CN)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesObject | Get-TextContent | Format-Text
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }

    # ReleaseNotesUrl (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
