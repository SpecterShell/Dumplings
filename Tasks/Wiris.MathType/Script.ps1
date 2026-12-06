param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://store.wiris.com/en/products/mathtype/download/windows' | ConvertFrom-Html

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'en'
  InstallerUrl    = $InstallerUrl = $Object1.SelectSingleNode('//*[@id="mt_en_open_modal"]').Attributes['data-content'].Value
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'de'
  InstallerUrl    = $InstallerUrl -replace '-en-', '-de-'
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'fr'
  InstallerUrl    = $InstallerUrl -replace '-en-', '-fr-'
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'ja'
  InstallerUrl    = $InstallerUrl -replace '-en-', '-jp-'
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'zh-Hans'
  InstallerUrl    = $InstallerUrl -replace '-en-', '-zh-'
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

# RealVersion
$Context.CurrentState.RealVersion = $Context.CurrentState.Version.Split('.')[0..2] -join '.'

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
