param($Context)

$Asset = (Invoke-WebRequest -Uri 'https://dl.barecompare.app/stable/v1/releases.win.json' | Read-ResponseContent | ConvertFrom-Json).Assets | Where-Object { $_.Type -eq 'Full' -and $_.PackageId -eq 'BareCompare' } | Sort-Object -Property { [ChunkVersion]$_.Version } -Bottom 1

# Version
$Context.CurrentState.Version = $Asset.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'exe'
  InstallerUrl  = "https://dl.barecompare.app/stable/v1/BareCompare-$($Context.CurrentState.Version)-win-Setup.exe"
}

$Update = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $Update
