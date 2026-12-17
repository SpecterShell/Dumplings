param($Context)

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://www.docusign.net/Signing/applet/new/DocuSignPKI.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator   = 'ETag'
  Method      = 'GET'
  ReadVersion = { param($Path) ($Path | Read-ProductVersionRawFromExe).ToString() }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
