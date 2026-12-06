param($Context)

$Object1 = Use-PlaywrightPage -Stealth -Headless {
  param($Page)
  $null = Open-PlaywrightPage -Page $Page -Uri 'https://www.mathworks.com/products/compiler/matlab-runtime.html'
  Read-PlaywrightPageContent -Page $Page
} | ConvertFrom-Html
$Object2 = $Object1.SelectSingleNode('//tr[contains(./td[2]//@href, ".zip")]')

# Version
$VersionMatches = [regex]::Matches($Object2.SelectSingleNode('./td[1]').InnerText, '(R20\d{2}[a-zA-Z]) \((\d+(?:\.\d+)+)\)')
$Context.CurrentState.Version = $VersionMatches.Groups[2].Value

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object2.SelectSingleNode('./td[2]//a[contains(@href, ".zip")]').Attributes['href'].Value
  ProductCode  = "MATLAB Runtime $($VersionMatches.Groups[1].Value)"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
switch -Regex ($TaskUpdate.StatusFlags -join '|') {
  'New|Changed|Updated' {
    Show-DumplingsTaskState -Context $Context
    Write-DumplingsTaskState -Context $Context
  }
  'Changed|Updated' {
    Send-DumplingsTaskMessage -Context $Context -FollowLog
    Submit-DumplingsTaskManifest -Context $Context
  }
}
