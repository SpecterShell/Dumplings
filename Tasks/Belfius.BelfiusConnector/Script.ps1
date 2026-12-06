param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://belfiusweb.belfius.be/F2CRenderingBelfiusWeb/GEPAResource/technology=ng1/gef0.gef1.gegn.LogonInput.diamlxscreen.json?resourceType=appl&locale=en_GB'
$Object2 = $Object1.WCMContentKeys.Where({ $_.key -eq 'screens/gef0.gef1.gegn/LogonSharedPCBRCB/T1TConnectorInstallWIN' }, 'First')[0].value | ConvertTo-HtmlDecodedText | Get-EmbeddedLinks

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = Join-Uri 'https://belfiusweb.belfius.be/' $Object2.Where({ try { $_.href.Contains('-x86.msi') } catch {} }, 'First')[0].href
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri 'https://belfiusweb.belfius.be/' $Object2.Where({ try { $_.href.Contains('-x64.msi') } catch {} }, 'First')[0].href
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+[a-zA-Z]?)').Groups[1].Value

# RealVersion
$Context.CurrentState.RealVersion = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
