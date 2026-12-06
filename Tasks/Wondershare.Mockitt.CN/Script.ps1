param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://modao.cc/feature/downloads' | ConvertFrom-Html

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = Join-Uri 'https://cdn-release.modao.cc/' $Object1.SelectSingleNode('//*[contains(@class, "btn-download-pc") and contains(@data-href, ".exe") and contains(@data-href, "ia32") and not(contains(@data-href, "modao-ai"))]').Attributes['data-href'].Value
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri 'https://cdn-release.modao.cc/' $Object1.SelectSingleNode('//*[contains(@class, "btn-download-pc") and contains(@data-href, ".exe") and contains(@data-href, "x64") and not(contains(@data-href, "modao-ai"))]').Attributes['data-href'].Value
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
