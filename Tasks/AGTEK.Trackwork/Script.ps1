param($Context)

$ExportAGTEKDownloadPage = Get-DumplingsTaskExport -From '#AGTEK' -Key 'AGTEKDownloadPage' | ConvertFrom-Html

function Read-Installer {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # InstallerSha256
  $Context.CurrentState.Installer[0]['InstallerSha256'] = (Get-FileHash -Path $InstallerFile -Algorithm SHA256).Hash
}

function Get-ReleaseNotes {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [datetime]::ParseExact(
      [regex]::Match($Object2.SelectSingleNode('./td[@class="td-release-date"]').InnerText, '(\d{1,2}[-/]\d{1,2}[-/]\d{2,4})').Groups[1].Value,
      'M/d/yyyy',
      $null
    ).ToString('yyyy-MM-dd')

    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = Join-Uri 'https://agtek.com/services-support/product-downloads/' $Object2.SelectSingleNode('./following-sibling::tr[contains(./td[@class="td-filename"], "version Notes")]/td[@class="td-button"]/a').Attributes['href'].Value
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

$Object1 = $ExportAGTEKDownloadPage
$Object2 = $Object1.SelectSingleNode('//tr[contains(./td[@class="td-filename"], "Trackwork")]')

# Version
$Context.CurrentState.Version = [regex]::Match($Object2.SelectSingleNode('./td[@class="td-version"]').InnerText, '(\d+(?:\.\d+)+)').Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object2.SelectSingleNode('./td[@class="td-button"]/a').Attributes['href'].Value
}

$Object3 = Invoke-WebRequest -Uri $Context.CurrentState.Installer[0].InstallerUrl -Method Head
$ETag = $Object3.Headers.ETag[0]

# Case 0: Force submit the manifest
if ($Global:DumplingsPreference.Contains('Force')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'Skip checking states'

  # ETag
  $Context.CurrentState.ETag = @($ETag)

  Read-Installer
  Get-ReleaseNotes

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
  Get-ReleaseNotes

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

Get-ReleaseNotes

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
