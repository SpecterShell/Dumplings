param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.msi') -and $_.name.StartsWith('skwir-') -and $_.name -match 'windows' -and $_.name.Contains('x86_64') -and $_.name -notmatch 'update|delta' } -Label 'Windows x64 Skwir MSI'
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  $InstallerUrl = $Update.CandidateState.Installer[0].InstallerUrl
  $Context.InstallerFiles[$InstallerUrl] = $InstallerFile = Get-TempFile -Uri $InstallerUrl
  $MsiInfo = Get-MsiInstallerInfo -Path $InstallerFile
  $DisplayVersion = $MsiInfo.DisplayVersion
  if ($DisplayVersion -and $DisplayVersion -ne $Update.CandidateState.Version) {
    $Update.CandidateState.RealVersion = $DisplayVersion
  }

  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if ($Release.body) {
      # The body opens with a standalone installation-instructions link, which is a download reference rather than a change.
      $Body = (($Release.body -split "`r?`n") | Where-Object { $_ -notmatch '^\s*\[Installation instructions\]\(' }) -join "`n"

      # ReleaseNotes (en-GB)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-GB'
        Key    = 'ReleaseNotes'
        Value  = $Body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message 'No ReleaseNotes (en-GB)'
    }

    # ReleaseNotesUrl (en-GB)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-GB'
      Key    = 'ReleaseNotesUrl'
      Value  = $Release.html_url
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
