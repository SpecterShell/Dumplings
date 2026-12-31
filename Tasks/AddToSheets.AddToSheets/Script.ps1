param($Context)

$Asset = (Invoke-RestMethod -Uri 'https://downloads.addtosheets.com/desktop/production/releases.win-x64.json').Assets | Where-Object { $_.Type -eq 'Full' -and $_.PackageId -eq 'com.siegerts.add-to-sheets' } | Sort-Object -Property { [ChunkVersion]$_.Version } -Bottom 1

# Version
$Context.CurrentState.Version = $Asset.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  InstallerUrl  = 'https://addtosheets.com/api/v1/desktop/download/windows'
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
