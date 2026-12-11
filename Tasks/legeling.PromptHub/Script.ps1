param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/legeling/PromptHub/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('x64') -and $_.name -match 'Setup' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('arm64') -and $_.name -match 'Setup' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = Invoke-RestMethod -Uri 'https://raw.githubusercontent.com/legeling/PromptHub/HEAD/CHANGELOG.md'

    if ($Object2 -match "(?ms)^(?<Header>## \[(?:v)?$([regex]::Escape($TaskUpdate.CandidateState.Version))\][^\r\n]*)\r?\n(?<Section>.*?)(?=^## \[|\z)") {
      # ReleaseNotesUrl
      $ReleaseNotesUrl = 'https://github.com/legeling/PromptHub/blob/HEAD/CHANGELOG.md#' + ($Matches.Header -replace '^##\s*', '' -replace '[^a-zA-Z0-9\-\s]+', '' -replace '\s+', '-').ToLower()

      $ReleaseNotesSection = $Matches.Section
      if ($ReleaseNotesSection -match '(?m)^<!--\s*lang:zh\s*-->') {
        # Since 0.6.5 the English and Chinese blocks are separated by a <!-- lang:zh --> marker
        $ReleaseNotesEnMarkdown = ($ReleaseNotesSection -split '(?ms)\r?\n\s*---\s*\r?\n\s*<!--\s*lang:zh\s*-->')[0]
        $ReleaseNotesZhMarkdown = ($ReleaseNotesSection -split '(?ms)<!--\s*lang:zh\s*-->')[-1]
      } else {
        # Older versions interleave the two languages: each Chinese entry is followed by its English translation as an indented sub-entry
        $ReleaseNotesZhLines = [System.Collections.Generic.List[string]]::new()
        $ReleaseNotesEnLines = [System.Collections.Generic.List[string]]::new()
        foreach ($Line in ($ReleaseNotesSection -split '\r?\n')) {
          if ($Line -match '^### (?<Zh>.+?) / (?<En>.+)$') {
            $ReleaseNotesZhLines.Add("### $($Matches.Zh)")
            $ReleaseNotesEnLines.Add("### $($Matches.En)")
          } elseif ($Line -match '^\s+- ') {
            $ReleaseNotesEnLines.Add(($Line -replace '^\s+- ', '- '))
          } elseif ($Line -match '^- ') {
            $ReleaseNotesZhLines.Add($Line)
          } elseif ([string]::IsNullOrWhiteSpace($Line)) {
            $ReleaseNotesZhLines.Add($Line)
            $ReleaseNotesEnLines.Add($Line)
          } elseif ($Line -match '[一-鿿]') {
            $ReleaseNotesZhLines.Add($Line)
          } else {
            $ReleaseNotesEnLines.Add($Line)
          }
        }
        $ReleaseNotesZhMarkdown = $ReleaseNotesZhLines -join "`n"
        $ReleaseNotesEnMarkdown = $ReleaseNotesEnLines -join "`n"
      }

      $ReleaseNotesEn = $ReleaseNotesEnMarkdown | Convert-MarkdownToHtml | Get-TextContent | Format-Text
      $ReleaseNotesZh = $ReleaseNotesZhMarkdown | Convert-MarkdownToHtml | Get-TextContent | Format-Text

      if (-not [string]::IsNullOrWhiteSpace($ReleaseNotesEn)) {
        # ReleaseNotes (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesEn
        }
        # ReleaseNotesUrl (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotesUrl'
          Value  = $ReleaseNotesUrl
        }
      }
      if (-not [string]::IsNullOrWhiteSpace($ReleaseNotesZh)) {
        # ReleaseNotes (zh-CN)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesZh
        }
        # ReleaseNotesUrl (zh-CN)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotesUrl'
          Value  = $ReleaseNotesUrl
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) and ReleaseNotesUrl for version $($TaskUpdate.CandidateState.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) and ReleaseNotesUrl for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
