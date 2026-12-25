param($Context)

# The IT-managed install page publishes the full installer as
# iPlato_toolbar_<version>_admin.msi. The app's own update catalog
# (buddyapi.mygp.com/bwm/v1/installers) only serves MSP patches, so the
# page remains the authoritative source for full-installer releases.

$DownloadPage = 'https://www.iplato.com/support-centre/installing-the-iplato-toolbar-via-a-centrally-controlled-it-team/'

$Page = Invoke-WebRequest -Uri $DownloadPage | ConvertFrom-Html

# Installer
$InstallerUrl = Join-Uri $DownloadPage $Page.SelectSingleNode('//a[contains(@href, "iPlato_toolbar_") and contains(@href, "_admin.msi")]').Attributes['href'].Value | ConvertTo-Https

# Version
$Context.CurrentState.Version = [regex]::Match($InstallerUrl, '(\d+(?:_\d+)+)').Groups[1].Value.Replace('_', '.')

$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'wix'
  InstallerUrl  = $InstallerUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
