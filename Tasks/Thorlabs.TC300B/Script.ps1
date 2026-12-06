param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.thorlabs.com/api/software_pages/check_updates?ItemID=TC300' | Read-ResponseContent | ConvertFrom-Xml

# Version
$Context.CurrentState.Version = $Object1.ItemID.SoftwarePkg.VersionNumber

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl         = $InstallerUrl = $Object1.ItemID.SoftwarePkg.DownloadLink.Replace('//thin01mstroc282prod.dxcloud.episerver.net/', '//media.thorlabs.com/')
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = "$($InstallerUrl | Split-Path -LeafBase).exe"
    }
  )
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.ItemID.SoftwarePkg.ReleaseDate | Get-Date -Format 'yyyy-MM-dd'

    # LicenseUrl (en-US)
    # $Context.CurrentState.Locale += [ordered]@{
    #   Locale = 'en-US'
    #   Key    = 'LicenseUrl'
    #   Value  = "https://www.thorlabs.com/software/TC300B/Software/V$($Context.CurrentState.Version)/License.zip"
    # }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
