param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64UserAsset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.exe') -and $_.name -match 'setup' -and $_.name.Contains('x64') -and $_.name -match 'volt' -and $_.name -match 'user' -and $_.name -notmatch 'system|beta|nightly|portable|update|delta' } -Label 'Windows x64 user setup'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  Scope         = 'user'
  InstallerUrl  = $X64UserAsset.browser_download_url | ConvertTo-UnescapedUri
}
$X64SystemAsset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.exe') -and $_.name -match 'setup' -and $_.name.Contains('x64') -and $_.name -match 'volt' -and $_.name -match 'system' -and $_.name -notmatch 'beta|nightly|portable|update|delta' } -Label 'Windows x64 system setup'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'inno'
  Scope         = 'machine'
  InstallerUrl  = $X64SystemAsset.browser_download_url | ConvertTo-UnescapedUri
}
$Arm64UserAsset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.exe') -and $_.name -match 'setup' -and $_.name.Contains('arm64') -and $_.name -match 'volt' -and $_.name -match 'user' -and $_.name -notmatch 'system|beta|nightly|portable|update|delta' } -Label 'Windows arm64 user setup'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'inno'
  Scope         = 'user'
  InstallerUrl  = $Arm64UserAsset.browser_download_url | ConvertTo-UnescapedUri
}
$Arm64SystemAsset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.exe') -and $_.name -match 'setup' -and $_.name.Contains('arm64') -and $_.name -match 'volt' -and $_.name -match 'system' -and $_.name -notmatch 'beta|nightly|portable|update|delta' } -Label 'Windows arm64 system setup'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'arm64'
  InstallerType = 'inno'
  Scope         = 'machine'
  InstallerUrl  = $Arm64SystemAsset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      $ReleaseNotesObject = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak'
      $Skip = $false
      $SkippedHeadingLevel = 0
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesObject.ChildNodes[0]; $Node; $Node = $Node.NextSibling) {
        if ($Node.Name -match '^h([1-2])$') {
          $HeadingLevel = [int]$Matches[1]
          if (-not $Skip -or $HeadingLevel -le $SkippedHeadingLevel) {
            $Skip = $Node.InnerText.Trim() -match "^(Install|What's Changed|New Contributors|Downloads|Hash(es)?|Checksums?|SHA-256)$"
            if ($Skip) { $SkippedHeadingLevel = $HeadingLevel }
          }
        }
        if (-not $Skip -or ($Node.Name -eq 'p' -and $Node.InnerText -match 'Full Changelog')) { $Node }
      }

      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) for version $($Update.CandidateState.Version)"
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
