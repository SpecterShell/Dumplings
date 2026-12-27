param($Context)

Import-DumplingsPlugin 'Browser.Playwright'
$Object1 = Use-PlaywrightPage -Stealth -Headless {
  param($Page)
  $null = Open-PlaywrightPage -Page $Page -Uri 'https://us.ipevo.com/pages/visualizer-ltse-download'
  Read-PlaywrightPageContent -Page $Page
} | ConvertFrom-Html

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl         = $InstallerUrl = $Object1.SelectSingleNode("//text()[.='Windows 8 and above']/following::a[contains(., 'Download')]").Attributes['href'].Value | ConvertTo-HtmlDecodedText
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = $InstallerUrl | Split-Path -LeafBase
    }
  )
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
