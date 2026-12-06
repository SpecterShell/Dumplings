param($Context)

$Prefix = 'https://www.babblevoice.com/files/'
$Object1 = Invoke-WebRequest -Uri $Prefix

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix ($Object1.Links.Where({ try { $_.href -match '^bv_desktop_(\d+(?:\.\d+)+)\.exe$' } catch {} }) | Sort-Object -Property { [ChunkVersion]([regex]::Match($_.href, '^bv_desktop_(\d+(?:\.\d+)+)\.exe$').Groups[1].Value) } -Bottom 1 | Select-Object -ExpandProperty 'href')
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
