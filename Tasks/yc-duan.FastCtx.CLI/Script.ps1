param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$Asset = Select-DumplingsAsset -Assets $Release.assets -Label 'x64 CLI archive' -Predicate { $_.name.EndsWith('.zip') -and $_.name.Contains('windows') -and $_.name.Contains('x86_64') }
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Release.body)) {
      $Document = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Skip = $false
      $SkippedHeadingLevel = 0
      $Nodes = for ($Node = $Document.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h([1-6])$') {
          $Level = [int]$Matches[1]
          if (-not $Skip -or $Level -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText -match '^\s*(Downloads?|Install|Installation|Hash(?:es)?|Checksums?|SHA-256)\s*$'
            if ($Skip) { $SkippedHeadingLevel = $Level }
          }
        }
        if (-not $Skip -and -not ($Node.Name -eq 'table' -and $Node.InnerText -match 'SHA-256')) { $Node }
      }
      if ($Nodes.Count) {
        # ReleaseNotes (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $Nodes | Get-TextContent | Format-Text
        }
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'No release notes in the GitHub body.'
    }

    # ReleaseNotesUrl: the release tag page is shared by both locales.
    $Update.CandidateState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = $Release.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
