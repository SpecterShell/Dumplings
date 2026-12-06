param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://api.office-ai.cn/private_server/v1/update' -Method Post -Body (
  @{
    OfficeAIServer = $Context.Status.Contains('New') ? '1.0.9' : $Context.LastState.Version
  } | ConvertTo-Json -Compress
)

if ([string]::IsNullOrWhiteSpace($Object1.version)) {
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message $Object1.desc
  return
}

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.bin_url.Replace('download.office-ai.cn', 'downloadcdn.office-ai.cn')
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
