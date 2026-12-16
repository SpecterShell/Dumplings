param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/XimilalaXiang/DeLive/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name.Contains('x64') }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.published_at.ToUniversalTime()

    # if (-not [string]::IsNullOrWhiteSpace($Object1.body)) {
    #   # ReleaseNotes (zh-CN)
    #   $TaskUpdate.CandidateState.Locale += [ordered]@{
    #     Locale = 'zh-CN'
    #     Key    = 'ReleaseNotes'
    #     Value  = $Object1.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
    #   }
    # } else {
    #   Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    # }

    # # ReleaseNotesUrl (zh-CN)
    # $TaskUpdate.CandidateState.Locale += [ordered]@{
    #   Locale = 'zh-CN'
    #   Key    = 'ReleaseNotesUrl'
    #   Value  = $Object1.html_url
    # }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $ReleaseNotesUrl = 'https://github.com/XimilalaXiang/DeLive/blob/HEAD/CHANGELOG.md'

    $Changelog = Invoke-RestMethod -Uri 'https://raw.githubusercontent.com/XimilalaXiang/DeLive/HEAD/CHANGELOG.md'
    $Version = [regex]::Escape($TaskUpdate.CandidateState.Version)
    $SectionMatch = [regex]::Match($Changelog, "(?ms)^## \[$Version\][^\r\n]*\r?\n(.*?)(?=^## \[|\z)")
    if ($SectionMatch.Success) {
      $ReleaseNotesEN = [System.Collections.Generic.List[string]]::new()
      $ReleaseNotesZH = [System.Collections.Generic.List[string]]::new()
      foreach ($Line in $SectionMatch.Groups[1].Value -split '\r?\n') {
        if ($Line -match '^\s*---\s*$') { continue }
        if ($Line -match '^#{1,6}\s+.*\s/\s.+$' -and $Line -match '[\p{IsCJKUnifiedIdeographs}]') {
          $Parts = $Line -split ' / ', 2
          $ReleaseNotesEN.Add($Parts[0])
          $ReleaseNotesZH.Add($Parts[1])
        } elseif ($Line -match '[\p{IsCJKUnifiedIdeographs}]') {
          $ReleaseNotesZH.Add($Line)
        } else {
          $ReleaseNotesEN.Add($Line)
        }
      }
      if (($ReleaseNotesEN -join '').Trim()) {
        # ReleaseNotes (en-US)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = ($ReleaseNotesEN -join "`n") | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
        }
      }
      if (($ReleaseNotesZH -join '').Trim()) {
        # ReleaseNotes (zh-CN)
        $TaskUpdate.CandidateState.Locale += [ordered]@{
          Locale = 'zh-CN'
          Key    = 'ReleaseNotes'
          Value  = ($ReleaseNotesZH -join "`n") | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
        }
      }

      $TitleMatch = [regex]::Match($Changelog, "(?m)^(## \[$Version\][^\r\n]*)$")
      # ReleaseNotesUrl (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesUrl + '#' + (($TitleMatch.Groups[1].Value -replace '^## ', '') -replace '[^a-zA-Z0-9\-\s]+', '' -replace '\s+', '-').ToLower()
      }
    } else {
      # ReleaseNotesUrl (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $ReleaseNotesUrl
      }
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) and ReleaseNotesUrl for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
