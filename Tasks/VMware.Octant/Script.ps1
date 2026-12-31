param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name -match '^octant_.*_Windows-64bit\.zip$' } -Label 'Windows x64 portable zip'
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}
$Arm64Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name -match '^octant_.*_Windows-arm64\.zip$' } -Label 'Windows arm64 portable zip'
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'arm64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $Arm64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  $Context.InstallerFiles[$Update.CandidateState.Installer[0].InstallerUrl] = $ArchiveFile = Get-TempFile -Uri $Update.CandidateState.Installer[0].InstallerUrl
  $Archive = [System.IO.Compression.ZipFile]::OpenRead($ArchiveFile)
  $Update.CandidateState.Installer[0]['NestedInstallerFiles'] = @([ordered]@{ RelativeFilePath = (@($Archive.Entries | Where-Object { $_.FullName -match '\.exe$' })[0].FullName -replace '/', '\') })
  $Archive.Dispose()

  $Context.InstallerFiles[$Update.CandidateState.Installer[1].InstallerUrl] = $ArchiveFile = Get-TempFile -Uri $Update.CandidateState.Installer[1].InstallerUrl
  $Archive = [System.IO.Compression.ZipFile]::OpenRead($ArchiveFile)
  $Update.CandidateState.Installer[1]['NestedInstallerFiles'] = @([ordered]@{ RelativeFilePath = (@($Archive.Entries | Where-Object { $_.FullName -match '\.exe$' })[0].FullName -replace '/', '\') })
  $Archive.Dispose()

  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    if (Test-HasMeaningfulReleaseBody -Body $Release.body) {
      # ReleaseNotes (en-US)
      $ReleaseNotesDocument = $Release.body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | ConvertFrom-Html
      $Skip = $false
      $SelectedNodes = [System.Collections.Generic.List[object]]::new()
      $Node = $ReleaseNotesDocument.FirstChild
      while ($null -ne $Node) {
        if ($Node.Name -match '^h[1-6]$') {
          $Skip = $Node.InnerText -match '^(Download|Checksums|Assets)$'
          if ($Node.InnerText -match '^v?\d+\.\d+') {
            $Node = $Node.NextSibling
            continue
          }
        }
        if (-not $Skip) { $SelectedNodes.Add($Node) }
        $Node = $Node.NextSibling
      }
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $SelectedNodes | Get-TextContent | Format-Text
      }

      # ReleaseNotesUrl (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotesUrl'
        Value  = $Release.html_url
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No meaningful release body for version $($Update.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
