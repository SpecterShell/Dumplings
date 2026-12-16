param($Context)

$Prefix = 'https://download.deepseek.com/dsh-desk/feeds/win-x64/'

$Object1 = Invoke-RestMethod -Uri "${Prefix}nightly.yml" | ConvertFrom-ElectronBuilderUpdateFeed

# Version
$Context.CurrentState.Version = $Object1.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.Files[0].Url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.ReleaseDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # The nightly version embeds the dsh release core, e.g. 0.1.7-rc.1.20260924.1 -> 0.1.7-rc.1
    $ReleaseVersion = $TaskUpdate.CandidateState.Version -match '^(.+)\.\d{8}\.\d+$' ? $Matches[1] : $TaskUpdate.CandidateState.Version

    $Object2 = Invoke-GitHubApi -Uri "https://api.github.com/repos/deepseek-ai/deepseek-harness/releases/tags/dsh-v${ReleaseVersion}"

    # ReleaseNotesUrl
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $null
    }
    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://github.com/deepseek-ai/deepseek-harness/releases'
    }

    if (-not [string]::IsNullOrWhiteSpace($Object2.body)) {
      # ReleaseNotesUrl (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $Object2.html_url
      }

      $ReleaseNotesObject = $Object2.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $ReleaseNotesEnTitleNode = $ReleaseNotesObject.SelectSingleNode("./h3[starts-with(@id, 'en-')]")
      $ReleaseNotesZhTitleNode = $ReleaseNotesObject.SelectSingleNode("./h3[starts-with(@id, 'cn-')]")

      if ($ReleaseNotesEnTitleNode) {
        $ReleaseNotesEnNodes = for ($Node = $ReleaseNotesEnTitleNode; $Node -and -not ($Node.Name -eq 'h3' -and $Node.Id -match '^cn-'); $Node = $Node.NextSibling) { $Node }
        # ReleaseNotes (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesEnNodes | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
      }

      if ($ReleaseNotesZhTitleNode) {
        $ReleaseNotesZhNodes = for ($Node = $ReleaseNotesZhTitleNode; $Node -and -not ($Node.Name -eq 'h3' -and $Node.Id -match '^en-'); $Node = $Node.NextSibling) { $Node }
        # ReleaseNotes (zh-CN)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesZhNodes | Get-TextContent | Format-Text
        }
        # ReleaseNotesUrl (zh-CN)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotesUrl'
          Value  = $Object2.html_url
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
