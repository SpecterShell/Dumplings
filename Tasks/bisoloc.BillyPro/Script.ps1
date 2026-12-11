param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$ZipAsset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.zip') } -Label 'Windows x64 portable archive'
$Context.CurrentState.Installer += [ordered]@{
  Architecture                = 'x64'
  InstallerType               = 'zip'
  NestedInstallerType         = 'portable'
  ArchiveBinariesDependOnPath = $true
  Commands                    = @('BillyPro')
  InstallerUrl                = $ZipAsset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  # BillyPro.exe loads bass.dll and libFLAC.dll from its own directory, so only the executable is exposed as a command.
  $Context.InstallerFiles[$Update.CandidateState.Installer[0].InstallerUrl] = $ArchiveFile = Get-TempFile -Uri $Update.CandidateState.Installer[0].InstallerUrl
  $Archive = [System.IO.Compression.ZipFile]::OpenRead($ArchiveFile)
  $Update.CandidateState.Installer[0]['NestedInstallerFiles'] = @($Archive.Entries | Where-Object { $_.FullName -ieq 'BillyPro.exe' } | ForEach-Object { [ordered]@{ RelativeFilePath = $_.FullName; PortableCommandAlias = 'BillyPro' } })
  $Archive.Dispose()

  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (-not [string]::IsNullOrWhiteSpace($Release.body)) {
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No release body for version $($Update.CandidateState.Version)"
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
