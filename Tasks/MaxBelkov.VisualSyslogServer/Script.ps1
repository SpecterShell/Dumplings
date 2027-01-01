param($Context)

$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$X86Asset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name -match '^visualsyslog_setup\.zip$' } -Label 'Windows x86 Inno setup zip'
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x86'
  InstallerType       = 'zip'
  NestedInstallerType = 'inno'
  InstallerUrl        = $X86Asset.browser_download_url | ConvertTo-UnescapedUri
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  $Context.InstallerFiles[$Update.CandidateState.Installer[0].InstallerUrl] = $ArchiveFile = Get-TempFile -Uri $Update.CandidateState.Installer[0].InstallerUrl
  $ExtractedFolder = Expand-TempArchive -Path $ArchiveFile -ExactRelativePath 'visualsyslog_setup.exe'
  try {
    # RealVersion
    Import-DumplingsPlugin 'Installer.Inno'
    $Update.CandidateState.RealVersion = Join-Path $ExtractedFolder 'visualsyslog_setup.exe' | Read-ProductVersionFromInno
  } finally {
    Remove-Item -LiteralPath $ExtractedFolder -Recurse -Force -ErrorAction SilentlyContinue
  }

  try {
    # ReleaseTime
    $Update.CandidateState.ReleaseTime = $Release.published_at.ToUniversalTime()

    $Changelog = Invoke-RestMethod -Uri 'https://raw.githubusercontent.com/MaxBelkov/visualsyslog/HEAD/changelog.txt'
    $ChangelogMatch = [regex]::Match($Changelog, "(?ms)^$([regex]::Escape($Update.CandidateState.Version))\s+\d{4}-\d{2}-\d{2}\r?\n\r?\n(?<Notes>.+?)(?=\r?\n\r?\n\d+\.\d+|\z)")
    if ($ChangelogMatch.Success) {
      # ReleaseNotes (en-US)
      $Update.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ChangelogMatch.Groups['Notes'].Value | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No changelog entry found for version $($Update.CandidateState.Version)"
    }

    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://github.com/MaxBelkov/visualsyslog/blob/HEAD/changelog.txt'
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
