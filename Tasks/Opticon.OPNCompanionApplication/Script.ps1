param($Context)

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://www.opticon.com/support/OPN-2001%20PC%20Application/OPN200x%20Setup.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator             = 'LastModified'
  LegacyState           = @{ ValidatorField = 'LastModified' }
  AllowRollback         = $true
  SkipOlderLastModified = $true
  ReadVersion           = { param($Path) (Get-NsisInfo -Path $Path).DisplayVersion }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
