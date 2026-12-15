param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$Asset = Select-DumplingsAsset -Assets $Release.assets -Label 'windows x86_64 msi' -Predicate {
  $_.name.EndsWith('.msi') -and $_.name.Contains('x86_64') -and $_.name -match 'Windows' -and $_.name -match 'StableView' -and $_.name -notmatch 'debug|update'
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  # Preserve the copyright notice from the tagged license, not the release year.
  $LicenseText = Invoke-RestMethod -Uri "https://raw.githubusercontent.com/Shubhamai/StableView/$($Release.tag_name)/LICENSE"
  if ($LicenseText -notmatch '(?m)^(Copyright [^\r\n]+)') { throw 'Missing StableView copyright notice' }
  $Update.CandidateState.Locale += [ordered]@{
    Locale = 'en-US'
    Key    = 'Copyright'
    Value  = $Matches[1]
  }

  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if ($Release.body) {
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'No release notes.'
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
