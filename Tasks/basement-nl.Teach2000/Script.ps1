param($Context)

$Object1 = Invoke-GitHubApi -Uri 'https://api.github.com/repos/basgroot/Teach2000/releases/latest'

# Version
$Context.CurrentState.Version = $Object1.tag_name -replace '^v'

# Installer
# The teach2000.org download link redirects to this GitHub release and then to a
# short-lived signed URL; the release asset URL is used directly as the stable source
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.assets.Where({ $_.name.EndsWith('.exe') -and $_.name -notmatch 'usb' }, 'First')[0].browser_download_url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
