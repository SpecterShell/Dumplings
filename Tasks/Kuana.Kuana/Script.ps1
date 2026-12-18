param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64 = Select-DumplingsAsset -Assets $Release.assets -Label 'x86_64 setup' -Predicate { $_.name -match '^Kuana-\d' -and $_.name.EndsWith('.exe') -and $_.name.Contains('x86_64') -and $_.name -match 'setup' }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  InstallerUrl  = $X64.browser_download_url | ConvertTo-UnescapedUri
}

$Arm64 = Select-DumplingsAsset -Assets $Release.assets -Label 'aarch64 setup' -Predicate { $_.name -match '^Kuana-\d' -and $_.name.EndsWith('.exe') -and $_.name.Contains('aarch64') -and $_.name -match 'setup' }
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'inno'
  InstallerUrl  = $Arm64.browser_download_url | ConvertTo-UnescapedUri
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
            $Skip = $Node.InnerText -match '^\s*(Downloads?|Hash(?:es)?|Checksums?|SHA-256)\s*$'
            if ($Skip) { $SkippedHeadingLevel = $Level }
          }
        }
        if (-not $Skip -and -not ($Node.Name -eq 'table' -and $Node.InnerText -match 'SHA-256')) { $Node }
      }
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Nodes | Get-TextContent | Format-Text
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
