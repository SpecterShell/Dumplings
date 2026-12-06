param($Context)

$Params = @{
  Method               = 'Post'
  Body                 = @{
    client = @{
      app    = @{
        id      = '100823621'
        version = $Context.LastState.Version ?? '11.2.0.303'
      }
      device = @{
        osVersion = '10.0.22000.0'
      }
    }
  } | ConvertTo-Json -Compress
  ContentType          = 'application/json'
  Headers              = @{
    Authorization       = 'Ojpjb20uaHVhd2VpLmNsb3VkLnBjOjo='
    'x-hw-auth-version' = 1
  }
  SkipHeaderValidation = $true
}

# Europe
# $Object1 = (Invoke-RestMethod -Uri 'https://conf-dre.cloud.dbankcloud.cn/configserver/v1/hicloud/configs/HiCloudPCUpgradeConfig' @Params).config.content | ConvertFrom-Json

# China
$Object2 = (Invoke-RestMethod -Uri 'https://conf-drcn.cloud.dbankcloud.cn/configserver/v1/hicloud/configs/HiCloudPCUpgradeConfig' @Params).config.content | ConvertFrom-Json

# Russia
# $Object3 = (Invoke-RestMethod -Uri 'https://conf-drru.cloud.dbankcloud.ru/configserver/v1/hicloud/configs/HiCloudPCUpgradeConfig' @Params).config.content | ConvertFrom-Json

# Version
$Context.CurrentState.Version = $Object2.configurations.version

# Installer
# $Context.CurrentState.Installer += [ordered]@{
#   Architecture = 'x64'
#   InstallerUrl = $Object1.configurations.fileInfo.Where({ $_.type -eq 2 }, 'First')[0].url
# }
$Context.CurrentState.Installer += [ordered]@{
  # InstallerLocale = 'zh-Hans-CN'
  Architecture = 'x64'
  InstallerUrl = $Object2.configurations.fileInfo.Where({ $_.type -eq 2 }, 'First')[0].url
}
# $Context.CurrentState.Installer += [ordered]@{
#   InstallerLocale = 'ru'
#   Architecture    = 'x64'
#   InstallerUrl    = $Object3.configurations.fileInfo.Where({ $_.type -eq 2 }, 'First')[0].url
# }

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.configurations.publishTime | ConvertFrom-UnixTimeMilliseconds
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object4 = Invoke-WebRequest -Uri $Object2.configurations.language.url | Read-ResponseContent | ConvertFrom-Xml

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object4.resource.'en-US'.text.value | Format-Text
    }
    # ReleaseNotes (zh-Hans)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-Hans'
      Key    = 'ReleaseNotes'
      Value  = $Object4.resource.'zh-CN'.text.value | Format-Text
    }
    # ReleaseNotes (zh-Hans-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-Hans-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object4.resource.'zh-CN'.text.value | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
