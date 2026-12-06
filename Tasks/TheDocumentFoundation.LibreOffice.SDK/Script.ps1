param($Context)

# Version
$Object1 = Invoke-WebRequest -Uri 'https://www.libreoffice.org/download/' | ConvertFrom-Html
$ShortVersion = $Object1.SelectNodes('//*[@class="version_heading"]').InnerText | ForEach-Object -Process { $_.Trim() } | Sort-Object -Property { [ChunkVersion]($_) } -Bottom 1

$Object2 = Invoke-WebRequest -Uri 'https://downloadarchive.documentfoundation.org/libreoffice/old/?C=N;O=D;V=1;F=0'
$Context.CurrentState.Version = ($Object2.Links.href -match "^$([regex]::Escape($ShortVersion))[\d\.]+/$")[0].TrimEnd('/')

# Installer
$Prefix = 'https://downloadarchive.documentfoundation.org/libreoffice/old/'
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = "${Prefix}$($Context.CurrentState.Version)/win/x86/LibreOffice_$($Context.CurrentState.Version)_Win_x86_sdk.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "${Prefix}$($Context.CurrentState.Version)/win/x86_64/LibreOffice_$($Context.CurrentState.Version)_Win_x86-64_sdk.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = "${Prefix}$($Context.CurrentState.Version)/win/aarch64/LibreOffice_$($Context.CurrentState.Version)_Win_aarch64_sdk.msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
