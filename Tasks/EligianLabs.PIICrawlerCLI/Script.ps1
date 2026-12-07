param($Context)

function Read-Installer {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  $InstallerFileExtracted = New-TempFolder
  Expand-Archive -Path $InstallerFile -DestinationPath $InstallerFileExtracted -Force
  $InstallerFile2 = Join-Path $InstallerFileExtracted 'piicrawler.exe' -Resolve
  # Version
  # Read the version statically from the string literals in the .rdata section (YY.MMDD.build)
  # The version is a compile-time constant and is the only string of this shape in the section
  $Section = (Get-PELayout -Path $InstallerFile2).Sections | Where-Object -Property Name -EQ '.rdata'
  $Stream = [System.IO.File]::OpenRead($InstallerFile2)
  try {
    $Stream.Position = $Section.RawOffset
    $Buffer = [byte[]]::new($Section.RawSize)
    $Read = 0
    while ($Read -lt $Buffer.Length) { $Read += $Stream.Read($Buffer, $Read, $Buffer.Length - $Read) }
  } finally {
    $Stream.Dispose()
  }
  $VersionCandidates = @([regex]::Matches([System.Text.Encoding]::ASCII.GetString($Buffer), '(?<![\d.])\d{2}\.\d{4}\.\d{4}(?![\d.])').Value | Sort-Object -Unique)
  if ($VersionCandidates.Count -ne 1) { throw "Failed to extract the version from the installer: $($VersionCandidates.Count) candidates found" }
  $Context.CurrentState.Version = $VersionCandidates[0]
  # InstallerSha256
  $Context.CurrentState.Installer[0]['InstallerSha256'] = (Get-FileHash -Path $InstallerFile -Algorithm SHA256).Hash
  Remove-Item -Path $InstallerFile, $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
}

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://downloads.eligian.com/piicrawler-cli-windows-signed.zip'
}

$Object1 = Invoke-WebRequest -Uri $Context.CurrentState.Installer[0].InstallerUrl -Method Head
$ETag = $Object1.Headers.ETag[0]

# Case 0: Force submit the manifest
if ($Global:DumplingsPreference.Contains('Force')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'Skip checking states'

  # ETag
  $Context.CurrentState.ETag = @($ETag)

  Read-Installer

  Show-DumplingsTaskState -Context $Context
  Write-DumplingsTaskState -Context $Context
  Send-DumplingsTaskMessage -Context $Context -FollowLog
  Submit-DumplingsTaskManifest -Context $Context
  return
}

# Case 1: The task is new
if ($Context.Status.Contains('New')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'New task'

  # ETag
  $Context.CurrentState.ETag = @($ETag)

  Read-Installer

  Show-DumplingsTaskState -Context $Context
  Write-DumplingsTaskState -Context $Context
  return
}

# Case 2: The ETag is unchanged
if ($ETag -in $Context.LastState.ETag) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest (Global)"
  return
}

Read-Installer

# Case 3: The current state has an invalid version
if ([string]::IsNullOrWhiteSpace($Context.CurrentState.Version)) {
  throw 'The current state has an invalid version'
}

# Case 4: The ETag has changed, but the SHA256 is not
if ($Context.CurrentState.Installer[0].InstallerSha256 -eq $Context.LastState.Installer[0].InstallerSha256) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'The ETag has changed, but the SHA256 is not'

  # ETag
  $Context.CurrentState.ETag = $Context.LastState.ETag + $ETag

  Write-DumplingsTaskState -Context $Context
  return
}

# ETag
$Context.CurrentState.ETag = @($ETag)

# Case 6: The ETag, the SHA256 and the version have changed
$CustomSingleUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
$SubmissionOptions = [ordered]@{}
if (($CustomSingleUpdate.StatusFlags -join '|') -notmatch 'Updated|Rollbacked') {
  # Case 5: The ETag and the SHA256 have changed, but the version is not
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'The ETag and the SHA256 have changed, but the version is not'
  $SubmissionOptions['IgnorePRCheck'] = $true
}
Show-DumplingsTaskState -Context $Context
Write-DumplingsTaskState -Context $Context
Send-DumplingsTaskMessage -Context $Context -FollowLog
Submit-DumplingsTaskManifest -Context $Context -SubmissionOptions $SubmissionOptions
