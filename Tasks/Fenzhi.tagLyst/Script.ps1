param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.taglyst.com/download-next' | ConvertFrom-Html

# Version
$Context.CurrentState.Version = [regex]::Match(
  $Object1.SelectSingleNode('//a[contains(./span/text(), "Windows版")]/preceding-sibling::span[1]').InnerText,
  'V([\d\.]+)'
).Groups[1].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.SelectSingleNode('//a[contains(./span/text(), "Windows版")]').Attributes['href'].Value
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
