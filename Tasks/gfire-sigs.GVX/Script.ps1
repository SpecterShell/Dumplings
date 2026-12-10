param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$Amd64Asset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '\.zip$' -Predicate { $_.name.Contains('amd64') -and $_.name -match 'windows' } -Label 'Windows x64 command-line zip'
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $Amd64Asset.browser_download_url | ConvertTo-UnescapedUri
}
$Arm64Asset = Select-DumplingsAsset -Assets $Release.assets -NamePattern '\.zip$' -Predicate { $_.name.Contains('arm64') -and $_.name -match 'windows' } -Label 'Windows arm64 command-line zip'
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'arm64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $Arm64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  # The extracted directory carries the version, so read the executable path from each archive.
  $Context.InstallerFiles[$Update.CandidateState.Installer[0].InstallerUrl] = $ArchiveFile = Get-TempFile -Uri $Update.CandidateState.Installer[0].InstallerUrl
  $Archive = [System.IO.Compression.ZipFile]::OpenRead($ArchiveFile)
  $Update.CandidateState.Installer[0]['NestedInstallerFiles'] = @([ordered]@{ RelativeFilePath = @($Archive.Entries | Where-Object { $_.FullName -match '\.exe$' })[0].FullName })
  $Archive.Dispose()

  $Context.InstallerFiles[$Update.CandidateState.Installer[1].InstallerUrl] = $ArchiveFile = Get-TempFile -Uri $Update.CandidateState.Installer[1].InstallerUrl
  $Archive = [System.IO.Compression.ZipFile]::OpenRead($ArchiveFile)
  $Update.CandidateState.Installer[1]['NestedInstallerFiles'] = @([ordered]@{ RelativeFilePath = @($Archive.Entries | Where-Object { $_.FullName -match '\.exe$' })[0].FullName })
  $Archive.Dispose()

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
