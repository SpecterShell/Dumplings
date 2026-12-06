param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://cache-download.real.com/free/windows/installer/stubinst/xml/rp25/stubinst_config_en.xml'

# Version
$Context.CurrentState.Version = $Object1.config.'package-list'.package.Where({ $_.id -eq 'rp' }, 'First')[0].pkg_version

# RealVersion
$Context.CurrentState.RealVersion = $Context.CurrentState.Version.Split('.')[0..2] -join '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Object1.config.distcodes.baseUri $Object1.config.distcodes.defaultDistcode.defaultOS.defaultLocale.installerpkg.uri | ConvertTo-Https
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
