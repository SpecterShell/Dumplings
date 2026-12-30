param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '\.msi$' -Predicate { $_.name -match 'x86_64|x64' } -Label 'Windows x64 MSI installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $FilteredBody = (($Release.body -split "\r?\n") | Where-Object { $_ -notmatch '^\*\*(?:macOS|Linux|Windows(?: \(preview\))?|Web):\*\*' }) -join "`n"
      $ReleaseNotesObject = $FilteredBody | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $FormatMattyNotes = {
        param([bool]$DropWhatsChanged)
        $Skip = $false
        $SkippedHeadingLevel = 0
        $Nodes = for ($Node = $ReleaseNotesObject.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
          if ($Node.Name -match '^h([1-6])$') {
            $HeadingLevel = [int]$Matches[1]
            if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
              $HeadingText = [System.Net.WebUtility]::HtmlDecode($Node.InnerText)
              $Skip = if ($DropWhatsChanged) {
                $HeadingText -match "(?i)^\W*(?:Downloads?|Install(?:ation)?|Checksums?|SHA-?256|What's Changed\b|New Contributors\b)"
              } else {
                $HeadingText -match '(?i)^\W*(?:Downloads?|Install(?:ation)?|Checksums?|SHA-?256)'
              }
              if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
            }
          }
          if ($Node.Name -eq 'p' -and $Node.InnerText -match '^\s*Full Changelog:') { $Skip = $false }
          if (-not $Skip) { $Node }
        }
        $Nodes | Get-TextContent | Format-Text
      }
      $ReleaseNotes = & $FormatMattyNotes $false
      if ($ReleaseNotes.Length -gt 10000) {
        $ReleaseNotes = & $FormatMattyNotes $true
      }
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotes
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No meaningful release body for version $($Update.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
