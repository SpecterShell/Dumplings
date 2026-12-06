param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://us.workplace.datto.com/download' | ConvertFrom-Html
$Object2 = $Object1.SelectSingleNode('//div[./div[@class="agentVersionText"] and contains(., "Windows")]')

# Version
$Context.CurrentState.Version = [regex]::Match(
  ($Object2.SelectSingleNode('./div[@class="agentVersionText"]').InnerText | ConvertTo-HtmlDecodedText),
  'Version ([\d\.]+)'
).Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'burn'
  InstallerUrl  = $Object2.SelectSingleNode('.//a').Attributes['href'].Value | ConvertTo-HtmlDecodedText
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'wix'
  InstallerUrl  = "https://us.workplace.datto.com/update/DattoWorkplace_x86_v$($Context.CurrentState.Version).msi"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = "https://us.workplace.datto.com/update/DattoWorkplace_x64_v$($Context.CurrentState.Version).msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
