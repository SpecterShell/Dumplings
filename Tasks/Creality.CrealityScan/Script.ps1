param($Context)

$Params = @{
  Method      = 'Post'
  Body        = @{
    page     = 1
    pageSize = 999
    platform = 1
    type     = 23
  } | ConvertTo-Json -Compress
  ContentType = 'application/json'
}
$Header = @{
  __CXY_APP_CH_   = 'creality'
  __CXY_APP_ID_   = 'creality_model'
  __CXY_APP_VER_  = $Context.Status.Contains('New') ? '2.5.14' : $Context.LastState.Version
  __CXY_BRAND_    = 'creality'
  __CXY_DUID_     = '00:00:00:00:00:00'
  __CXY_OS_LANG_  = '0'
  __CXY_OS_VER_   = 'win'
  __CXY_PLATFORM_ = '11'
  __CXY_TIMEZONE_ = '0'
}

# Global en-US
$Object1 = Invoke-RestMethod -Uri 'https://api.crealitycloud.com/api/cxy/search/softwareSearch' -Headers $Header @Params
$Version = [regex]::Match($Object1.result.list[0].versionNumber, '(\d+(?:\.\d+)+)').Groups[1].Value
# China en-US
$Object2 = Invoke-RestMethod -Uri 'https://api.crealitycloud.cn/api/cxy/search/softwareSearch' -Headers $Header @Params
$VersionCN = [regex]::Match($Object2.result.list[0].versionNumber, '(\d+(?:\.\d+)+)').Groups[1].Value

if ($Version -ne $VersionCN) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: Global: ${Version}, China: ${VersionCN}"
  return
}

# Version
$Context.CurrentState.Version = $Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl         = $Object1.result.list[0].fileUrl
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = $Object1.result.list[0].name
    }
  )
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale      = 'zh-CN'
  InstallerUrl         = $Object2.result.list[0].fileUrl
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = $Object2.result.list[0].name
    }
  )
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object1.result.list[0].createTime | ConvertFrom-UnixTimeSeconds

    # ReleaseNotes (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object1.result.list[0].description | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  foreach ($Installer in $TaskUpdate.CandidateState.Installer) {
    $Context.InstallerFiles[$Installer.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Installer.InstallerUrl
    # RealVersion
    $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromExe
  }

  try {
    # Global zh-CN
    $Object3 = Invoke-RestMethod -Uri 'https://api.crealitycloud.com/api/cxy/search/softwareSearch' -Headers @{
      __CXY_APP_CH_   = 'creality'
      __CXY_APP_ID_   = 'creality_model'
      __CXY_APP_VER_  = $Context.Status.Contains('New') ? '6.2.0.2828' : $Context.LastState.Version
      __CXY_BRAND_    = 'creality'
      __CXY_DUID_     = '00:00:00:00:00:00'
      __CXY_OS_LANG_  = '1'
      __CXY_OS_VER_   = 'win'
      __CXY_PLATFORM_ = '11'
      __CXY_TIMEZONE_ = '0'
    } @Params

    # ReleaseNotes (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object3.result.list[0].description | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
$SkipMajorMismatch = $TaskUpdate.ShouldSubmit -and ($TaskUpdate.CandidateState.Version.Split('.')[0] -ne $Context.Config.WinGetIdentifier.Split('.')[-1])
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -SkipSubmit:$SkipMajorMismatch
if ($SkipMajorMismatch) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message 'Major version update. The WinGet package needs to be updated'
}
