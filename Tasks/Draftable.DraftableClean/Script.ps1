param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://dl.draftable.com/clean/releases.win.json').Assets | Where-Object -FilterScript { $_.Type -eq 'Full' } | Sort-Object -Property { [ChunkVersion]($_.Version) } -Bottom 1

# Version
$Context.CurrentState.Version = $Object1.Version -replace '-build\.\d+$'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'exe'
  InstallerUrl  = "https://dl.draftable.com/clean/DraftableCleanSetup-$($Object1.Version).exe"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'wix'
  InstallerUrl  = "https://dl.draftable.com/clean/DraftableCleanSystem-$($Context.CurrentState.Version).msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
