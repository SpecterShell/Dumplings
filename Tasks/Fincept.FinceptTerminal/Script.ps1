param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.exe') -and $_.name -match 'x64' -and $_.name -match 'setup' } -Label 'Windows x64 installer'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  InstallerUrl  = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Skip = $false
      $SkippedHeadingLevel = 0
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesDocument.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h([1-6])$') {
          $HeadingLevel = [int]$Matches[1]
          if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText -match '(?:^|[^\p{L}\p{N}])(?:Downloads?|Assets?|Requirements|Install(?:ation)?|Checksums?|SHA-?256)\b'
            if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
          }
        }
        if ($Skip) { continue }
        if ($Node.Name -eq 'table' -and $Node.InnerText -match 'Platform|Flatpak|\.exe|\.deb|\.dmg|SHA-?256') { continue }
        if ($Node.InnerText -match 'full installation instructions|Code signing policy') { continue }
        $Node
      }
      $ReleaseNotes = if ($ReleaseNotesNodes) { $ReleaseNotesNodes | Get-TextContent | Format-Text } else { $null }
      if (-not [string]::IsNullOrWhiteSpace($ReleaseNotes) -and $ReleaseNotes -notmatch '^Fincept Terminal v[\d.]+[\r\n]+Native C\+\+20 financial intelligence terminal[^\r\n]*$') {
        # ReleaseNotes (en-US)
        $Update.CandidateState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotes
        }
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
