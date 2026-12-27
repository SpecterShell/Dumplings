param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.avid.com/products/avid-link' | ConvertFrom-Html
$Object2 = [Newtonsoft.Json.Linq.JObject]::Parse($Object1.SelectSingleNode('//script[@id="__NEXT_DATA__"]').InnerHtml).SelectTokens('$..[?(@.text && @.text =~ /Download for Windows/)]').Where({ $true }, 'First')[0].ToString() | ConvertFrom-Json

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object2.url | ConvertTo-UnescapedUri
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  foreach ($Installer in $TaskUpdate.CandidateState.Installer) {
    $Context.InstallerFiles[$Installer.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Installer.InstallerUrl
    $InstallerFileExtracted = New-TempFolder
    7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $InstallerFile 'AvidLinkSetup.exe' | Out-Host
    $InstallerFile2 = Join-Path $InstallerFileExtracted 'AvidLinkSetup.exe'
    Import-DumplingsPlugin 'Installer.InstallShield'
    $InstallerInfo = Get-InstallShieldMsiInfo -Path $InstallerFile2 -Name 'Avid Link.msi'
    # RealVersion
    $TaskUpdate.CandidateState.RealVersion = $InstallerInfo.DisplayVersion
    Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
