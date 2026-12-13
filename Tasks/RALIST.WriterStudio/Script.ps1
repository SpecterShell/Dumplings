param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/RALIST/writer-studio-releases/releases/latest'

# Version
$Context.CurrentState.Version = $Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('amd64') -and $_.name -match 'installer' -and $_.name.Contains($Version) }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
      # Each release appends localized Known issues subheadings, a "Source SHA" line, and an "Asset SHA-256" block.
      $ReleaseNotesDocument = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Skip = $false
      $SkippedHeadingLevel = 0
      $SkipHeadingPattern = '(?i)(SHA-256|Checksum|Hash|Download|校验和|下载)|^\s*(Русский|Russian|Español|Spanish|Português|Portuguese|Deutsch|German|Français|French|Italiano|Italian|Polski|Polish|Українська|Ukrainian|日本語|Japanese|한국어|Korean|中文|简体中文|繁體中文)(\s*\([^)]*\))?\s*$'
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h([1-6])$') {
          $HeadingLevel = [int]$Matches[1]
          if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText -match $SkipHeadingPattern
            if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
          }
        }
        if (-not $Skip -and $Node.InnerText -notmatch '(?i)^\s*Source SHA:') { $Node }
      }
      $ReleaseNotesText = if ($ReleaseNotesNodes) { $ReleaseNotesNodes | Get-TextContent | Format-Text } else { $null }

      if (-not [string]::IsNullOrWhiteSpace($ReleaseNotesText)) {
        # ReleaseNotes (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesText
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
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

  foreach ($LocaleSpec in @(
      @{ Locale = 'ru-RU'; Path = 'ru' }
      @{ Locale = 'es';    Path = 'es' }
      @{ Locale = 'pt-BR'; Path = 'pt' }
    )) {
    # Clear any stale version-anchored ReleaseNotesUrl before attempting localized lookup.
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = $LocaleSpec.Locale
      Key    = 'ReleaseNotesUrl'
      Value  = $null
    }

    try {
      $LocalizedUpdatesUrl = "https://authr.app/$($LocaleSpec.Path)/updates/"
      $LocalizedUpdatesDocument = Invoke-WebRequest -Uri $LocalizedUpdatesUrl | ConvertFrom-Html
      $LocalizedReleaseArticle = $LocalizedUpdatesDocument.SelectSingleNode("//article[@id='$Version']")
      if ($LocalizedReleaseArticle) {
        $LocalizedNotesNodes = $LocalizedReleaseArticle.SelectNodes('./*[not(self::header)]')
        $LocalizedNotesText = if ($LocalizedNotesNodes) { $LocalizedNotesNodes | Get-TextContent | Format-Text } else { $null }
        if (-not [string]::IsNullOrWhiteSpace($LocalizedNotesText)) {
          $TaskUpdate.CandidateState.Locale += [ordered]@{
            Locale = $LocaleSpec.Locale
            Key    = 'ReleaseNotes'
            Value  = $LocalizedNotesText
          }
          $TaskUpdate.CandidateState.Locale += [ordered]@{
            Locale = $LocaleSpec.Locale
            Key    = 'ReleaseNotesUrl'
            Value  = "${LocalizedUpdatesUrl}#${Version}"
          }
        } else {
          Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes ($($LocaleSpec.Locale)) for version $($TaskUpdate.CandidateState.Version)"
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes ($($LocaleSpec.Locale)) for version $($TaskUpdate.CandidateState.Version)"
      }
    } catch {
      Write-DumplingsTaskWarning -Context $Context -Message "Could not read the release notes ($($LocaleSpec.Locale))" -ErrorRecord $_
    }
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
