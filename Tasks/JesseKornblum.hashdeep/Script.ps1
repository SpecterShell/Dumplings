param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name -match '^md5deep-.*\.zip$' } -Label 'Windows portable zip'
$InstallerUrl = $Asset.browser_download_url | ConvertTo-UnescapedUri
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $InstallerUrl
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x86'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $InstallerUrl
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  $Context.InstallerFiles[$InstallerUrl] = $ArchiveFile = Get-TempFile -Uri $InstallerUrl
  $Archive = [System.IO.Compression.ZipFile]::OpenRead($ArchiveFile)
  try {
    $ExePaths = @($Archive.Entries | Where-Object { $_.FullName -match '\.exe$' } | ForEach-Object { $_.FullName -replace '/', '\' } | Sort-Object)
    $Update.CandidateState.Installer[0]['NestedInstallerFiles'] = @(
      $ExePaths | Where-Object { $_ -match '64\.exe$' } | ForEach-Object {
        [ordered]@{
          RelativeFilePath = $_
        }
      }
    )
    $Update.CandidateState.Installer[1]['NestedInstallerFiles'] = @(
      $ExePaths | Where-Object { $_ -notmatch '64\.exe$' } | ForEach-Object {
        [ordered]@{
          RelativeFilePath = $_
        }
      }
    )
  } finally {
    $Archive.Dispose()
  }

  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    $ReleaseBody = ($Release.body -split '(?m)^To compile from source code')[0].Trim()
    if (Test-HasMeaningfulReleaseBody -Body $ReleaseBody) {
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseBody | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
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
