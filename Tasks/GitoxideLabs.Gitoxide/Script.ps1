param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X86Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name -match '^gitoxide-max-.*-i686-pc-windows-msvc\.zip$' } -Label 'Windows x86 gitoxide-max zip'
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x86'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $X86Asset.browser_download_url | ConvertTo-UnescapedUri
}
$X64Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name -match '^gitoxide-max-.*-x86_64-pc-windows-msvc\.zip$' } -Label 'Windows x64 gitoxide-max zip'
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $X64Asset.browser_download_url | ConvertTo-UnescapedUri
}
$Arm64Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name -match '^gitoxide-max-.*-aarch64-pc-windows-msvc\.zip$' } -Label 'Windows arm64 gitoxide-max zip'
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'arm64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $Arm64Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState
if ($Update.NeedsMetadata) {
  foreach ($Installer in $Update.CandidateState.Installer) {
    $Context.InstallerFiles[$Installer.InstallerUrl] = $ArchiveFile = Get-TempFile -Uri $Installer.InstallerUrl
    $Archive = [System.IO.Compression.ZipFile]::OpenRead($ArchiveFile)
    try {
      $GixEntry = @($Archive.Entries | Where-Object { $_.Name -ceq 'gix.exe' })[0].FullName -replace '/', '\'
      $EinEntry = @($Archive.Entries | Where-Object { $_.Name -ceq 'ein.exe' })[0].FullName -replace '/', '\'
      $Installer['NestedInstallerFiles'] = @(
        [ordered]@{ RelativeFilePath = $GixEntry }
        [ordered]@{ RelativeFilePath = $EinEntry }
      )
    } finally {
      $Archive.Dispose()
    }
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
