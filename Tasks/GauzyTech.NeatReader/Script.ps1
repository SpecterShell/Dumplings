param($Context)

# # Global
# $Object1 = Invoke-WebRequest -Uri 'https://www.neat-reader.com/download/start-download?target=windows' | ConvertFrom-Html
# $Version1 = $Object1.SelectSingleNode('/html/body/input[2]').Attributes['value'].Value.Trim()

# China
$Object2 = Invoke-WebRequest -Uri 'https://www.neat-reader.cn/downloads/windows' | ConvertFrom-Html
$Version2 = [regex]::Match(
  $Object2.SelectSingleNode('/html/body/div[3]/div/div/p[3]').InnerText,
  '([\d\.]+)'
).Groups[1].Value

# if ($Version1 -ne $Version2) {
#   Write-DumplingsTaskLog -Context $Context -Message "Global version: ${Version1}"
#   Write-DumplingsTaskLog -Context $Context -Message "China version: ${Version2}"
#   throw 'Inconsistent versions detected'
# }

# Version
$Context.CurrentState.Version = $Version2

# Installer
# $Context.CurrentState.Installer += [ordered]@{
#   InstallerUrl = "https://neat-reader-release.oss-cn-hongkong.aliyuncs.com/NeatReader Setup ${Version1}.exe"
# }
$Context.CurrentState.Installer += [ordered]@{
  # InstallerLocale = 'zh-CN'
  InstallerUrl = $Object2.SelectSingleNode('/html/body/div[3]/div/div/div[1]/a[1]').Attributes['href'].Value | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
