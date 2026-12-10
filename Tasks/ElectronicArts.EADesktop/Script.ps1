param($Context)

# The global config is served as application/octet-stream, and contains keys with different casing that clash in PSCustomObject
$Object1 = [System.Text.Encoding]::UTF8.GetString((Invoke-WebRequest -Uri 'https://desktop-config.juno.ea.com/globalConfig.json').Content) | ConvertFrom-Json -AsHashtable
$Object2 = Invoke-RestMethod -Uri "$($Object1.updater.url)/autopatch/upgrade/buckets/92"
$Object3 = Invoke-RestMethod -Uri "$($Object1.updater.url)/autopatch/versions/$($Object2.recommended.version)?locale=en-US"

# Version
$Context.CurrentState.Version = $Object2.recommended.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object3.installerURL
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
