param($Context)

$Body = @{
  interfaceName = 'com.ifp.ota.update.service.api.UpdateDataApiService'
  method        = 'getUpdateData'
  superParams   = @(
    @{
      type  = 'com.ifp.ota.update.service.dto.update.UpdateGetDto'
      value = @{
        appKey      = $Global:DumplingsSecret.ClevershareKey
        deviceMac   = ''
        platform    = 'android_rom'
        policyId    = ''
        tag         = ''
        versionCode = $Context.Status.Contains('New') ? '5.4.2.3367' : $Context.LastState.Version
      }
    }
  )
} | ConvertTo-Json -Compress -Depth 5
$TimeStamp = [System.DateTimeOffset]::Now.ToUnixTimeMilliseconds().ToString()
$Hash = [System.BitConverter]::ToString(
  [System.Security.Cryptography.MD5]::HashData(
    [System.Text.Encoding]::UTF8.GetBytes("body$($Body.Replace('"', ''))methodgetUpdateDatamoduleifp-ota-platformrpcTypedubbotimestamp${TimeStamp}$($Global:DumplingsSecret.ClevershareSecret)".Replace(' ', ''))
  )
).Replace('-', '')

$Object1 = Invoke-RestMethod -Uri 'https://api.bytello.com/' -Method Post -Headers @{
  method    = 'getUpdateData'
  module    = 'ifp-ota-platform'
  rpcType   = 'dubbo'
  timestamp = $TimeStamp
  appKey    = 'ifp-ota-app'
  sign      = $Hash
} -Body $Body -ContentType 'application/json'

if (-not $Object1.data.hasUpdate) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# Version
$Context.CurrentState.Version = $Object1.data.targetVersionCode

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.data.downloadUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.data.updateStartTime | Get-Date | ConvertTo-UtcDateTime -Id 'China Standard Time'

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.data.updateDesc | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
