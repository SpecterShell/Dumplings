param($Context)

$Page = Invoke-WebRequest -Uri 'https://www.huaweicloud.com/product/officeace/download.html'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Page.Links.Where({ try { $_.href -match 'OfficeAce' -and $_.href.EndsWith('.exe') -and $_.href -match 'x64' -and $_.href -match 'setup' } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
