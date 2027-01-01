param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$Exe = Select-DumplingsAsset -Assets $Release.assets -Label 'x64 setup' -Predicate { $_.name.EndsWith('.exe') -and $_.name.Contains('x64') -and $_.name -match 'setup' }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Exe.browser_download_url | ConvertTo-UnescapedUri
}
$Msi = Select-DumplingsAsset -Assets $Release.assets -Label 'x64 msi' -Predicate { $_.name.EndsWith('.msi') -and $_.name.Contains('x64') }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = $Msi.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $Document = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $FilterNodes = {
        param([string]$SkipPattern)
        $Skip = $false
        $SkippedHeadingLevel = 0
        for ($Node = $Document.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
          if ($Node.Name -match '^h([1-6])$') {
            $Level = [int]$Matches[1]
            if (-not $Skip -or $Level -le $SkippedHeadingLevel) {
              $Skip = $Node.InnerText -match $SkipPattern
              if ($Skip) { $SkippedHeadingLevel = $Level }
            }
          }
          if (-not $Skip -and -not ($Node.Name -eq 'table' -and $Node.InnerText -match 'SHA-256')) { $Node }
        }
      }
      $ReleaseNotesText = (& $FilterNodes '^\s*(Downloads?|Hash(?:es)?|Checksums?|SHA-256|Verification)\s*$') | Get-TextContent | Format-Text
      if ($ReleaseNotesText.Length -gt 10000) {
        $ReleaseNotesText = (& $FilterNodes '^\s*(Fixed|Downloads?|Hash(?:es)?|Checksums?|SHA-256|Verification)\s*$') | Get-TextContent | Format-Text
      }
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesText
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'No release notes in the GitHub body.'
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
