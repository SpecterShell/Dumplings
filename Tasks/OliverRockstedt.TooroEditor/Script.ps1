param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Version = $Release.tag_name -replace '^release-'
$Context.CurrentState.Version = $Version

# Installer: the Windows MSI is delivered inside a ZIP. The sibling .exe.zip holds the portable
# binary instead of an installer and is left out of the manifest route.
$Archive = Select-DumplingsAsset -Assets $Release.assets -Label 'windows x64 msi archive' -Predicate {
  $_.name.EndsWith('-x86_64-windows.msi.zip')
}

# The archive member is named after the version, so it is derived from the selected asset name
# rather than assumed: tooro-editor-<version>-x86_64-windows.msi.zip -> tooro-editor-<version>-x86_64.msi
$NestedMsi = $Archive.name -replace '-windows\.msi\.zip$', '.msi'

$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerType        = 'zip'
  NestedInstallerType  = 'wix'
  NestedInstallerFiles = @([ordered]@{ RelativeFilePath = $NestedMsi })
  InstallerUrl         = $Archive.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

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
