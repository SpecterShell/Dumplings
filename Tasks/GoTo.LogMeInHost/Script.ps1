param($Context)

function Read-Installer {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # Version
  Import-DumplingsPlugin 'Installer.MSI'
  $Context.CurrentState.Version = $InstallerFile | Read-ProductVersionFromMsi
  # InstallerSha256
  $Context.CurrentState.Installer[0]['InstallerSha256'] = (Get-FileHash -Path $InstallerFile -Algorithm SHA256).Hash
  # ProductCode
  $Context.CurrentState.Installer[0]['ProductCode'] = $InstallerFile | Read-ProductCodeFromMsi
  # AppsAndFeaturesEntries
  $Context.CurrentState.Installer[0]['AppsAndFeaturesEntries'] = @([ordered]@{ UpgradeCode = $InstallerFile | Read-UpgradeCodeFromMsi })
}

$Prefix = 'https://support.logmein.com/pro/help/pro-downloads-view-all'
$Object1 = Invoke-RestMethod -Uri 'https://support.logmein.com/api/i/pro/help/pro-downloads-view-all'
$Object2 = $Object1.components.Where({ $_.component -eq 'BrowseTree' }, 'First')[0].data.articleBody.content
$Object3 = $Object2 | Get-EmbeddedLinks

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix ($Object3.Where({ try { ([uri]$_.href).AbsolutePath.EndsWith('/logmein.msi') } catch {} }, 'First')[0].href) | Split-Uri -LeftPart 'Path'
}

$ETag = (Invoke-WebRequest -Uri $Context.CurrentState.Installer[0].InstallerUrl -Method Head).Headers.ETag[0]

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

if ($Context.Status.Contains('New')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'New task'

  # ETag
  $Context.CurrentState.ETag = @($ETag)

  Read-Installer

  Show-DumplingsTaskState -Context $Context
  Write-DumplingsTaskState -Context $Context
  return
}

if ($ETag -in $Context.LastState.ETag) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest (Global)"
  return
}

Read-Installer

if ([string]::IsNullOrWhiteSpace($Context.CurrentState.Version)) {
  throw 'The current state has an invalid version'
}

if ($Context.CurrentState.Installer[0].InstallerSha256 -eq $Context.LastState.Installer[0].InstallerSha256) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'The ETag has changed, but the SHA256 is not'

  # ETag
  $Context.CurrentState.ETag = $Context.LastState.ETag + $ETag

  Write-DumplingsTaskState -Context $Context
  return
}

# ETag
$Context.CurrentState.ETag = @($ETag)

$CustomSingleUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($CustomSingleUpdate.StatusFlags -join '|') {
  'Updated|Rollbacked' {
    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
    Send-DumplingsTaskMessage -Context $Context -FollowLog
    Submit-DumplingsTaskManifest -Context $Context
  }
  default {
    Write-DumplingsTaskLog -Context $Context -Level Info -Message 'The ETag and the SHA256 have changed, but the version is not'
    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
    Send-DumplingsTaskMessage -Context $Context -FollowLog
    Submit-DumplingsTaskManifest -Context $Context -SubmissionOptions @{ IgnorePRCheck = $true }
  }
}
