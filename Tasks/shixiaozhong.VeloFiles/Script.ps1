param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$Asset = $Release.assets | Where-Object { $_.name.StartsWith('VeloFiles-') -and $_.name.EndsWith('-windows-x64-setup.exe') } | Select-Object -First 1
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  $Candidate = $Update.CandidateState
  $Candidate.Locale += [ordered]@{
    Locale = 'en-US'
    Key    = 'ReleaseNotesUrl'
    Value  = $null
  }
  try {
    if ($Release.published_at) {
      $Candidate.ReleaseTime = $Release.published_at.ToUniversalTime()
    }

    if (-not [string]::IsNullOrWhiteSpace($Release.body)) {
      $Body = $Release.body -replace '(?ms)^## Downloads \(Windows x64\).*?(?=^See |^## |^\*\*Full Changelog|\z)', ''
      $ReleaseNotesDocument = $Body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Skip = $false
      $SkippedHeadingLevel = 0
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesDocument.FirstChild; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h([1-6])$') {
          $HeadingLevel = [int]$Matches[1]
          if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText -match '^\s*(Downloads?|Hash(?:es)?|Checksums?|SHA-256|Verification|下载|校验和)\s*$'
            if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
          }
        }
        if (-not $Skip -and -not ($Node.Name -eq 'table' -and $Node.InnerText -match 'SHA-256')) { $Node }
      }
      $Notes = if ($ReleaseNotesNodes) { $ReleaseNotesNodes | Get-TextContent | Format-Text } else { $null }
      if (-not [string]::IsNullOrWhiteSpace($Notes)) {
        $Candidate.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $Notes
        }
        if (-not [string]::IsNullOrWhiteSpace($Release.html_url)) {
          $Candidate.Locale += [ordered]@{
            Locale = 'en-US'
            Key    = 'ReleaseNotesUrl'
            Value  = $Release.html_url
          }
        }
      } else {
        Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Candidate.Version)"
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Candidate.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
