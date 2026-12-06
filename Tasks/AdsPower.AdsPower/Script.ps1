param($Context)

# x86
$Object1 = Invoke-RestMethod -Uri 'https://api.adspower.net/client/sys-client-version/get-latest-version?system=com_win32'
# x64
$Object2 = Invoke-RestMethod -Uri 'https://api.adspower.net/client/sys-client-version/get-latest-version?system=com_win64'

if ($Object1.data.version -ne $Object2.data.version) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: x86: $($Object1.data.version), x64: $($Object2.data.version)"
  return
}

# Version
$Context.CurrentState.Version = $Object2.data.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = $Object1.data.url
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2.data.url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.data.release.'en-US' | Format-Text
    }
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.data.release.'zh-CN' | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Prefix = $Object1.data.latest

    $Object3 = Invoke-RestMethod -Uri "${Prefix}latest.yml" | ConvertFrom-Yaml

    if ($Object3.version -eq $Context.CurrentState.Version) {
      # ReleaseTime
      $Context.CurrentState.ReleaseTime = $Object3.releaseDate | Get-Date -AsUTC
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
