param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'nullsoft'
  InstallerUrl  = 'https://ssp.bytello.com/download?agent=d'
}

# Version
$Context.CurrentState.Version = [regex]::Match((Get-RedirectedUrls -Uri $Context.CurrentState.Installer[0].InstallerUrl -Method GET -UserAgent $DumplingsBrowserUserAgent | Select-Object -Last 1), '(\d+(?:\.\d+){3})').Groups[1].Value

$Context.CurrentState.Installer += [ordered]@{
  InstallerType        = 'zip'
  NestedInstallerType  = 'wix'
  InstallerUrl         = 'https://ssp.bytello.com/download?agent=g'
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = "BytelloShare_Win_$($Context.CurrentState.Version).msi"
    }
  )
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
