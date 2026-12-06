param($Context)

$WebSession = [Microsoft.PowerShell.Commands.WebRequestSession]::new()
$null = Invoke-RestMethod -Uri 'https://yuanbao.tencent.com/api/anon/login' -Method Post -Headers @{ Cookie = 'hy_source=web' } -Body (
  @{
    device_id   = (New-Guid).Guid
    device_type = 1
  } | ConvertTo-Json -Compress
) -ContentType 'application/json' -WebSession $WebSession
$Object2 = Invoke-RestMethod -Uri 'https://yuanbao.tencent.com/api/info/general' -WebSession $WebSession

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object2.appBaseConfig.pcDownloadUrl.windows
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, 'yuanbao_(\d+\.\d+\.\d+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object2.appBaseConfig.updateContext | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
