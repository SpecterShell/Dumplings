param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.zip') } -Label 'Windows portable zip'
$InstallerUrl = $Asset.browser_download_url | ConvertTo-UnescapedUri
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x86'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $InstallerUrl
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $InstallerUrl
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  $Context.InstallerFiles[$InstallerUrl] = $ArchiveFile = Get-TempFile -Uri $InstallerUrl
  $Archive = [System.IO.Compression.ZipFile]::OpenRead($ArchiveFile)
  try {
    $Update.CandidateState.Installer[0]['NestedInstallerFiles'] = @([ordered]@{
        RelativeFilePath = (@($Archive.Entries | Where-Object { $_.FullName -match 'Win32/Crinkler\.exe$' })[0].FullName -replace '/', '\')
      })
    $Update.CandidateState.Installer[1]['NestedInstallerFiles'] = @([ordered]@{
        RelativeFilePath = (@($Archive.Entries | Where-Object { $_.FullName -match 'Win64/Crinkler\.exe$' })[0].FullName -replace '/', '\')
      })
  } finally {
    $Archive.Dispose()
  }

  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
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
