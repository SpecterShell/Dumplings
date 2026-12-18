param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$Exe = Select-DumplingsAsset -Assets $Release.assets -Label 'x64 NSIS setup' -Predicate { $_.name.EndsWith('.exe') -and $_.name.Contains('gallery') -and $_.name.Contains('x64') -and $_.name.Contains('without-fonts') -and $_.name -match 'setup' }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $Exe.browser_download_url | ConvertTo-UnescapedUri
}
$Msi = Select-DumplingsAsset -Assets $Release.assets -Label 'x64 MSI' -Predicate { $_.name.EndsWith('.msi') -and $_.name.Contains('gallery') -and $_.name.Contains('x64') -and $_.name.Contains('without-fonts') }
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
      $Skip = $false
      $SkippedHeadingLevel = 0
      $Nodes = for ($Node = $Document.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h([1-6])$') {
          $Level = [int]$Matches[1]
          if (-not $Skip -or $Level -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText -match '^\s*(Downloads?|SDK and utility crates|Changes in this release|Added|Fixed|Documentation|CI|Changed|Performance|Tests|Style|Maintenance|Verification|Commit audit|Runtime verification report)\s*$'
            if ($Skip) { $SkippedHeadingLevel = $Level }
          }
        }
        if ($Node.Name -eq 'blockquote' -and $Node.InnerText -match 'Download the matching') { continue }
        if (-not $Skip) { $Node }
      }
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Nodes | Get-TextContent | Format-Text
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
