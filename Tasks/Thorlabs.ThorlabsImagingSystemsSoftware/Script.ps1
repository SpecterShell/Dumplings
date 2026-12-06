param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.thorlabs.com/api/software_pages/check_updates?ItemID=ThorCam' | Read-ResponseContent | ConvertFrom-Xml

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object1.ItemID.SoftwarePkg.Where({ $_.DownloadLink.Contains('x86') }, 'First')[0].DownloadLink.Replace('//thin01mstroc282prod.dxcloud.episerver.net/', '//media.thorlabs.com/')
}
$VersionX86 = $Object1.ItemID.SoftwarePkg.Where({ $_.DownloadLink.Contains('x86') }, 'First')[0].VersionNumber

$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.ItemID.SoftwarePkg.Where({ $_.DownloadLink.Contains('x64') }, 'First')[0].DownloadLink.Replace('//thin01mstroc282prod.dxcloud.episerver.net/', '//media.thorlabs.com/')
}
$VersionX64 = $Object1.ItemID.SoftwarePkg.Where({ $_.DownloadLink.Contains('x64') }, 'First')[0].VersionNumber

if ($VersionX86 -ne $VersionX64) {
  Write-DumplingsTaskLog -Context $Context -Message "x86 version: ${VersionX86}"
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: ${VersionX64}"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $VersionX64

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  $Context.InstallerFiles[$Context.CurrentState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl
  # RealVersion
  $Context.CurrentState.RealVersion = $InstallerFile | Read-ProductVersionFromExe

  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.ItemID.SoftwarePkg.Where({ $_.DownloadLink.Contains('x64') }, 'First')[0].ReleaseDate | Get-Date -Format 'yyyy-MM-dd'

    # LicenseUrl
    # $Context.CurrentState.Locale += [ordered]@{
    #   Locale = 'en-US'
    #   Key    = 'LicenseUrl'
    #   Value  = "https://www.thorlabs.com/software/THO/ThorCam/ThorCam_V$($Context.CurrentState.Version)/EULA.rtf"
    # }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
