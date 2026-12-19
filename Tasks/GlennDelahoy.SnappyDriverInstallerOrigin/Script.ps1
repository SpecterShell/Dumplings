param($Context)

$Prefix = 'https://www.glenn.delahoy.com/snappy-driver-installer-origin/'
$Object1 = Invoke-WebRequest -Uri $Prefix

# Installer
$Context.CurrentState.Installer += $InstallerX86 = [ordered]@{
  Architecture        = 'x86'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $InstallerUrl = Join-Uri $Prefix $Object1.Links.Where({ try { $_.href -match 'SDIO_\d+(?:\.\d+)+\.zip$' } catch {} }, 'First')[0].href
}
$Context.CurrentState.Installer += $InstallerX64 = [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = $InstallerUrl
}

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$Context.InstallerFiles[$InstallerUrl] = $InstallerFile = Get-TempFile -Uri $InstallerUrl
$ZipFile = [System.IO.Compression.ZipFile]::OpenRead($InstallerFile)
# NestedInstallerFiles
$InstallerX86['NestedInstallerFiles'] = @([ordered]@{ RelativeFilePath = $ZipFile.Entries.Where({ $_.Name -like 'SDIO_R*.exe' }, 'First')[0].FullName.Replace('/', '\'); PortableCommandAlias = 'sdio' })
$InstallerX64['NestedInstallerFiles'] = @([ordered]@{ RelativeFilePath = $ZipFile.Entries.Where({ $_.Name -like 'SDIO_x64_R*.exe' }, 'First')[0].FullName.Replace('/', '\'); PortableCommandAlias = 'sdio' })
$ZipFile.Dispose()

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = [System.IO.StreamReader]::new((Invoke-WebRequest -Uri 'https://www.glenn.delahoy.com/downloads/sdio/changelog.txt').RawContentStream)

    while (-not $Object2.EndOfStream) {
      $String = $Object2.ReadLine()
      if ($String -match "^Version $([regex]::Escape($TaskUpdate.CandidateState.Version))") {
        break
      }
    }
    if (-not $Object2.EndOfStream) {
      $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
      while (-not $Object2.EndOfStream) {
        $String = $Object2.ReadLine()
        if ($String -match '\d{1,2}\W+[a-zA-Z]+\W+20\d{2}') {
          # ReleaseTime
          $TaskUpdate.CandidateState.ReleaseTime = [regex]::Match($String, '(\d{1,2}\W+[a-zA-Z]+\W+20\d{2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
        } elseif ($String -notmatch '^Version \d+(\.\d+)+') {
          $ReleaseNotesObjects.Add($String)
        } else {
          break
        }
      }
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObjects | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
