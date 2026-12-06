param($Context)

$Object1 = Get-TempFile -Uri 'https://go.microsoft.com/fwlink/?linkid=2309700'
$Object2 = 7z.exe e -y -so $Object1 'cabJson.json' | ConvertFrom-Json
Remove-Item -Path $Object1 -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'

# Version
$Context.CurrentState.Version = $Object2.latestVersion

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object2.downloadUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
