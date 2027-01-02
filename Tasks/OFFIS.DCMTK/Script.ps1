param($Context)

$AnnounceResponse = Invoke-WebRequest -Uri 'https://dicom.offis.de/download/dcmtk/release/ANNOUNCE'
$AnnounceText = if ($AnnounceResponse.Content -is [byte[]]) { [System.Text.Encoding]::UTF8.GetString($AnnounceResponse.Content) } else { [string]$AnnounceResponse.Content }

# Version
$Context.CurrentState.Version = [regex]::Match($AnnounceText, 'Version\s+(\d+(?:\.\d+)+)\s+of\s+the\s+OFFIS\s+DCMTK').Groups[1].Value

$BinIndex = (Invoke-WebRequest -Uri 'https://dicom.offis.de/download/dcmtk/release/bin/').Content
$X64File = "dcmtk-$($Context.CurrentState.Version)-win64-dynamic.zip"
$X86File = "dcmtk-$($Context.CurrentState.Version)-win32-dynamic.zip"
if ($BinIndex -notmatch [regex]::Escape($X64File) -or $BinIndex -notmatch [regex]::Escape($X86File)) {
  throw "Expected DCMTK Windows dynamic archives ($X64File, $X86File) were not found in release/bin/."
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x64'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = "https://dicom.offis.de/download/dcmtk/release/bin/$X64File"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture        = 'x86'
  InstallerType       = 'zip'
  NestedInstallerType = 'portable'
  InstallerUrl        = "https://dicom.offis.de/download/dcmtk/release/bin/$X86File"
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($Update.NeedsMetadata) {
  $Context.InstallerFiles[$Update.CandidateState.Installer[0].InstallerUrl] = $ArchiveFile = Get-TempFile -Uri $Update.CandidateState.Installer[0].InstallerUrl
  $Archive = [System.IO.Compression.ZipFile]::OpenRead($ArchiveFile)
  $Update.CandidateState.Installer[0]['NestedInstallerFiles'] = @($Archive.Entries | Where-Object { $_.FullName -match '/bin/[^/]+\.exe$' } | Sort-Object FullName | ForEach-Object { [ordered]@{ RelativeFilePath = $_.FullName.Replace('/', '\') } })
  $Archive.Dispose()

  $Context.InstallerFiles[$Update.CandidateState.Installer[1].InstallerUrl] = $ArchiveFile = Get-TempFile -Uri $Update.CandidateState.Installer[1].InstallerUrl
  $Archive = [System.IO.Compression.ZipFile]::OpenRead($ArchiveFile)
  $Update.CandidateState.Installer[1]['NestedInstallerFiles'] = @($Archive.Entries | Where-Object { $_.FullName -match '/bin/[^/]+\.exe$' } | Sort-Object FullName | ForEach-Object { [ordered]@{ RelativeFilePath = $_.FullName.Replace('/', '\') } })
  $Archive.Dispose()

  try {
    # ReleaseTime
    if ($AnnounceText -match 'OFFIS e\.V\., Oldenburg, Germany,\s*(\d{4}-\d{2}-\d{2})') {
      $Update.CandidateState.ReleaseTime = [datetime]::ParseExact($Matches[1], 'yyyy-MM-dd', [cultureinfo]::InvariantCulture)
    }

    # ReleaseNotesUrl (en-US)
    $Update.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = 'https://dicom.offis.de/download/dcmtk/release/ANNOUNCE'
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
