param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://nartick.com/'
$AppScriptUrl = 'https:' + [regex]::Match($Object1.Content, '//static\.flicker\.cool/flicker-home/static/js/app\.[0-9a-f]+\.js').Value
$Object2 = Invoke-WebRequest -Uri $AppScriptUrl
$Match = [regex]::Match($Object2.Content, '="(\d+(?:\.\d+)+)",\w+="([^"]*)",\w+="nartick://"')

$Prefix = "https://static.flicker.cool/flicker/download/stable/$($Match.Groups[1].Value)$($Match.Groups[2].Value)/win32/"
$Object3 = Invoke-RestMethod -Uri "${Prefix}latest.yml" | ConvertFrom-Yaml

# Version
$Context.CurrentState.Version = $Object3.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = "${Prefix}$($Object3.files[0].url)"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object3.releaseDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
