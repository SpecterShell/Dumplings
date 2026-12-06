param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://readpaper.com/api/microService-acl/dic/public/app/getListByAppIdAndParentIdNameAvailable?appId=aiKnowledge&parentIdName=ClientDownloadManage'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.data.Where({ $_.groupName -eq 'windows' -and $_.downloadChannel.Contains('官方下载') }, 'First')[0].downloadUrl
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
