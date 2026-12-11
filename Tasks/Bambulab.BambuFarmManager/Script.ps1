param($Context)

$ReleaseNotesSkipHeading = '下载链接|Download Links'

# Version and installer come from the official Bambu Lab wiki quick start page.
$Object = Invoke-WebRequest -Uri 'https://wiki.bambulab.com/en/software/bambu-farm-manager'
if ($Object.Content -notmatch 'bambu-farm-manager-client-v(\d+(?:\.\d+)+)-x64\.exe') {
  throw 'No Bambu Farm Manager Client installer link found on the official wiki page'
}

# Version
$Context.CurrentState.Version = $Matches[1]

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = "https://public-cdn.bblmw.com/upgrade/farm-manager/bambu-farm-manager-client-v$($Context.CurrentState.Version)-x64.exe"
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  # The release notes index links one page per release, mirrored under /zh/ for the Chinese notes.
  $NotesIndex = Invoke-WebRequest -Uri 'https://wiki.bambulab.com/en/software/bambu-farm-release-notes'
  $NotesLink = $NotesIndex.Links.Where({ $_.outerHTML -match "Client V$([regex]::Escape($Update.CandidateState.Version))\b" -and $_.href -match '/software/bambu-farm-release-notes/' }, 'First')
  if ($NotesLink.Count) {
    $NotesEnUrl = [Uri]::new([Uri]'https://wiki.bambulab.com/en/software/bambu-farm-release-notes', $NotesLink[0].href).AbsoluteUri
    $NotesZhUrl = $NotesEnUrl -replace '^https://wiki\.bambulab\.com/en/', 'https://wiki.bambulab.com/zh/'
  } else {
    Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No release notes page linked for version $($Update.CandidateState.Version)"
    $NotesEnUrl = 'https://wiki.bambulab.com/en/software/bambu-farm-release-notes'
    $NotesZhUrl = 'https://wiki.bambulab.com/zh/software/bambu-farm-release-notes'
  }

  # ReleaseNotesUrl (en-US)
  $Update.CandidateState.Locale += [ordered]@{
    Locale = 'en-US'
    Key    = 'ReleaseNotesUrl'
    Value  = $NotesEnUrl
  }

  # ReleaseNotesUrl (zh-CN)
  $Update.CandidateState.Locale += [ordered]@{
    Locale = 'zh-CN'
    Key    = 'ReleaseNotesUrl'
    Value  = $NotesZhUrl
  }

  try {
    if ($NotesLink.Count) {
      $NotesEn = Invoke-WebRequest -Uri $NotesEnUrl | ConvertFrom-Html

      # ReleaseTime
      $Update.CandidateState.ReleaseTime = $NotesEn.SelectSingleNode('//page').Attributes['created-at'].Value | Get-Date -AsUTC

      $NotesEn.SelectNodes("//a[@class='toc-anchor']") | ForEach-Object { $null = $_.Remove() }
      $TitleNodes = $NotesEn.SelectNodes('//h2')
      if ($TitleNodes.Count) {
        $ReleaseNotesNodes = for ($Node = $TitleNodes.Where({ $_.InnerText -notmatch $ReleaseNotesSkipHeading }, 'First')[0]; $Node; $Node = $Node.NextSibling) { $Node }
        # ReleaseNotes (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No release notes section for version $($Update.CandidateState.Version)"
      }

      $NotesZh = Invoke-WebRequest -Uri $NotesZhUrl | ConvertFrom-Html
      $NotesZh.SelectNodes("//a[@class='toc-anchor']") | ForEach-Object { $null = $_.Remove() }
      $ZhTitleNodes = $NotesZh.SelectNodes('//h2')
      if ($ZhTitleNodes.Count) {
        $ZhReleaseNotesNodes = for ($Node = $ZhTitleNodes.Where({ $_.InnerText -notmatch $ReleaseNotesSkipHeading }, 'First')[0]; $Node; $Node = $Node.NextSibling) { $Node }
        # ReleaseNotes (zh-CN)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ZhReleaseNotesNodes | Get-TextContent | Format-Text
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No Chinese release notes section for version $($Update.CandidateState.Version)"
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
