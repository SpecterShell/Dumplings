param($Context)

$Object1 = Invoke-GitHubApi -Uri "https://api.github.com/repos/kamjin3086/chatless/releases/latest"

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

if ($Context.CurrentState.Version -match '^test-') {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "The version $($Context.CurrentState.Version) is a pre-release version"
  return
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name -match 'setup' -and $_.name.Contains('x64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.msi') -and $_.name.Contains('x64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      $ReleaseNotesObject = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      foreach ($ReleaseNotesLocale in @('zh-CN', 'en-US')) {
        $ReleaseNotesTitleNode = $ReleaseNotesObject.SelectSingleNode("./h2[normalize-space(.)='$ReleaseNotesLocale']")
        if ($ReleaseNotesTitleNode) {
          $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -notin @('h1', 'h2', 'hr'); $Node = $Node.NextSibling) {
            if ($Node.Name -match '^h[3-6]$' -and $Node.InnerText -match '^\s*(?:下载|Downloads?|Install(?:ation)?|Checksums?|Assets)\s*:?\s*$') { break }
            $Node
          }
          $ReleaseNotes = $ReleaseNotesNodes | Get-TextContent | Format-Text
          if (-not [string]::IsNullOrWhiteSpace($ReleaseNotes)) {
            # ReleaseNotes ($ReleaseNotesLocale)
            $TaskUpdate.CandidateState.Locale += [ordered]@{
              Locale = $ReleaseNotesLocale
              Key    = 'ReleaseNotes'
              Value  = $ReleaseNotes
            }
          } else {
            Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes ($ReleaseNotesLocale) for version $($TaskUpdate.CandidateState.Version)"
          }
        } else {
          Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes ($ReleaseNotesLocale) for version $($TaskUpdate.CandidateState.Version)"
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
    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Object1.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
