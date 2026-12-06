param($Context)

# $Object1 = Invoke-WebRequest -Uri 'https://cdn.xsplit.com/updater/login/update.aiu' | Read-ResponseContent -Encoding 'windows-1252' | ConvertFrom-Ini
$Object1 = Invoke-WebRequest -Uri 'https://cdn.xsplit.com/updater/manual/update.aiu' | Read-ResponseContent -Encoding 'windows-1252' | ConvertFrom-Ini

# Version
$Context.CurrentState.Version = $Object1.Update.ProductVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'msi'
  InstallerUrl  = $Object1.Update.URL -replace '\.exe$', '.msi'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
