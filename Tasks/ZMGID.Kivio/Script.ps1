param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/ZMGID/kivio/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('x64') -and $_.name -match 'setup' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'

      # The What's New section carries Chinese and English text inline in every bullet; the
      # Downloads section and the installer links/hashes are excluded
      $ReleaseNotesTitleNode = $ReleaseNotesObject.SelectSingleNode("./h2[contains(text(), `"What's New`")]")
      if ($ReleaseNotesTitleNode) {
        $ChineseLines = @()
        $EnglishLines = @()
        $SectionNodes = for ($N = $ReleaseNotesTitleNode.NextSibling; $N -and $N.Name -notin @('hr', 'h1', 'h2'); $N = $N.NextSibling) { $N }
        foreach ($Node in $SectionNodes) {
          foreach ($Line in ($Node | Get-TextContent) -split "`n") {
            $Clean = ($Line -replace '\*\*', '' -replace '`', '').TrimStart('-', ' ').Trim()
            if (-not $Clean) { continue }
            if ($Clean -match '^(?<zt>.+?)\s+/\s+(?<et>.+?)\.\s+(?<rest>.+)$') {
              $TitleCN = $Matches['zt']
              $TitleEN = $Matches['et']
              $Rest = $Matches['rest']
              if ($Rest -match '^(?<zb>.+。)\s*(?<eb>[^一-鿿].*)$') {
                $ChineseLines += "- ${TitleCN}. $($Matches['zb'])"
                $EnglishLines += "- ${TitleEN}. $($Matches['eb'])"
              } else {
                $ChineseLines += "- ${TitleCN}. $Rest"
                $EnglishLines += "- ${TitleEN}. $Rest"
              }
            } else {
              $ChineseLines += $Clean
              $EnglishLines += $Clean
            }
          }
        }
        # ReleaseNotes (zh-CN)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ChineseLines | Format-Text
        }
        # ReleaseNotes (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $EnglishLines | Format-Text
        }
      } else {
        # Older releases are Chinese only
        # ReleaseNotes (zh-CN)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesObject | Get-TextContent | Format-Text
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes for version $($TaskUpdate.CandidateState.Version)"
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
