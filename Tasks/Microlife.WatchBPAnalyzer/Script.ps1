param($Context)

$Prefix = 'https://www.microlife.com/support/software-professional-products'
$Object1 = Invoke-WebRequest -Uri $Prefix | ConvertFrom-Html

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.SelectSingleNode('//h2[contains(text(), "WatchBP Analyzer (2G)")]/following::a[contains(@href, ".exe")]').Attributes['href'].Value | Split-Uri -LeftPart Path | ConvertTo-UnescapedUri
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
