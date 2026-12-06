param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://cn-north-4-hdn-koocli.obs.cn-north-4.myhuaweicloud.com/cli/latest/version.txt'

# Version
$Context.CurrentState.Version = $Object1.Content.Trim()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl         = "https://cn-north-4-hdn-koocli.obs.cn-north-4.myhuaweicloud.com/cli/$($Context.CurrentState.Version)/huaweicloud-cli-windows-amd64.zip"
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath     = 'hcloud.exe'
      PortableCommandAlias = 'hcloud'
    }
  )
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
