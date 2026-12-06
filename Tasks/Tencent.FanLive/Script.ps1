param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://y.qq.com/download/download.js' | Get-EmbeddedJson -StartsFrom 'MusicJsonCallback(' | ConvertFrom-Json).data.Where({ $_.ID -eq 16 }, 'First')[0]

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Flink1
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+){2,})').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
