param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://device.harmonyos.com/cn/develop/ide/' | ConvertFrom-Html

$InstallerNameNode = $Object1.SelectSingleNode('//div[contains(@class,"isdownLoad") and contains(./p/text(), "devicetool") and contains(./p/text(), "windows")]')

# Version
$Context.CurrentState.Version = [regex]::Match(
  $InstallerNameNode.InnerText,
  '(\d+\.\d+\.\d+\.\d+)'
).Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl         = [regex]::Match($InstallerNameNode.SelectSingleNode('./following-sibling::a').Attributes['onclick'].Value, "'(https?://.+?)'").Groups[1].Value
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = "devicetool-windows-tool-$($Context.CurrentState.Version).exe"
    }
  )
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  # RealVersion
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
