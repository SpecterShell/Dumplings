param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://autoupdate.opera.com/' -Method Post -Body @"
<?xml version="1.0"?>
<autoupdate schema-version="2.2" type="manual">
  <system>
    <platform>
      <opsys>Windows</opsys>
      <opsys-arch>x86_64</opsys-arch>
      <opsys-version>10</opsys-version>
      <arch>x64</arch>
      <package>EXE</package>
    </platform>
  </system>
  <product>
    <name>Opera Developer</name>
    <version>$($Context.Status.Contains('New') ? '121.0.5544.0' : $Context.LastState.Version)</version>
  </product>
</autoupdate>
"@

if ($Object1.GetElementsByTagName('product').Count -eq 0) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest, skip checking"
  return
}

# Version
$Context.CurrentState.Version = $Object1.autoupdate.product.files.file.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = "https://get.geo.opera.com/pub/opera-developer/$($Context.CurrentState.Version)/win/Opera_Developer_$($Context.CurrentState.Version)_Setup.exe"
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = "https://get.geo.opera.com/pub/opera-developer/$($Context.CurrentState.Version)/win/Opera_Developer_$($Context.CurrentState.Version)_Setup_x64.exe"
}
$Arm64Url = "https://get.geo.opera.com/pub/opera-developer/$($Context.CurrentState.Version)/win/Opera_Developer_$($Context.CurrentState.Version)_Setup_arm64.exe"
if ((Invoke-WebRequest -Uri $Arm64Url -Method Head -MaximumRetryCount 0 -SkipHttpErrorCheck).StatusCode -ne 200) {
  Write-DumplingsTaskLog -Context $Context -Level Warning -Message "The arm64 installer for version $($Context.CurrentState.Version) is not available yet, skip checking"
  return
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Arm64Url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
