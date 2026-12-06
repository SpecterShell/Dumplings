param($Context)

# x64
$Prefix1 = 'https://releases.todayai.cn/apps/today/desktop/windows-cn/release/x64/'
$Object1 = Invoke-RestMethod -Uri "${Prefix1}latest.yml" | ConvertFrom-Yaml

# arm64
$Prefix2 = 'https://releases.todayai.cn/apps/today/desktop/windows-cn/release/arm64/'
$Object2 = Invoke-RestMethod -Uri "${Prefix2}latest.yml" | ConvertFrom-Yaml

if ($Object1.version -ne $Object2.version) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x64: $($Object1.version), arm64: $($Object2.version)"
  return
}

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri $Prefix1 $Object1.files[0].url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = Join-Uri $Prefix2 $Object2.files[0].url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated' {
    try {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $Object1.releaseDate | Get-Date -AsUTC
    } catch {
      Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
    }

    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Changed|Updated' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
    Submit-DumplingsTaskManifest -Context $Context
  }
}
