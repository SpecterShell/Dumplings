param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://developer.huawei.com/consumer/cn/deveco-studio/' | ConvertFrom-Html

$InstallerNameNode = $Object1.SelectSingleNode('//div[contains(@class,"isdownLoad") and contains(./p/text(), "devecostudio") and contains(./p/text(), "windows")]')

# Version
$Context.CurrentState.Version = [regex]::Match(
  $InstallerNameNode.InnerText,
  '(\d+\.\d+\.\d+\.\d+)'
).Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl         = $InstallerNameNode.SelectSingleNode('./following-sibling::a').Attributes['href'].Value
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = "$($InstallerNameNode.InnerText.Trim() | Split-Path -LeafBase)\deveco-studio-$($Context.CurrentState.Version).exe"
    }
  )
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  # RealVersion
  $Object2 = Get-TempFile -Uri $Context.CurrentState.Installer[0].InstallerUrl | Expand-TempArchive -CollisionAction Rename |
    Join-Path -ChildPath $Context.CurrentState.Installer[0].NestedInstallerFiles[0].RelativeFilePath |
    ForEach-Object -Process { 7z.exe e -y -so $_ 'product-info.json' } | ConvertFrom-Json
  $Context.CurrentState.RealVersion = $Object2.buildNumber
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
