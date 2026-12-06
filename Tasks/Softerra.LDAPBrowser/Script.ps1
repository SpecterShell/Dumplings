param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.ldapadministrator.com/download.htm' | ConvertFrom-Html

# Version
$Context.CurrentState.Version = $Object1.SelectSingleNode('//div[contains(@class, "tabs-content__item")][2]//dt[contains(text(), "Version:")]/following-sibling::dd').InnerText.Trim()

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'en-US'
  Architecture    = 'x86'
  InstallerUrl    = "https://downloads.softerra.com/ldapadmin/ldapbrowser-$($Context.CurrentState.Version)-x86-eng.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'en-US'
  Architecture    = 'x64'
  InstallerUrl    = "https://downloads.softerra.com/ldapadmin/ldapbrowser-$($Context.CurrentState.Version)-x64-eng.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'de-DE'
  Architecture    = 'x86'
  InstallerUrl    = "https://downloads.softerra.com/ldapadmin/ldapbrowser-$($Context.CurrentState.Version)-x86-deu.msi"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'de-DE'
  Architecture    = 'x64'
  InstallerUrl    = "https://downloads.softerra.com/ldapadmin/ldapbrowser-$($Context.CurrentState.Version)-x64-deu.msi"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [datetime]::ParseExact(
      [regex]::Match($Object1.SelectSingleNode('//div[contains(@class, "tabs-content__item")][2]//dt[contains(text(), "Release Date:")]/following-sibling::dd').InnerText.Trim(), '(\d{1,2}/\d{1,2}/20\d{2})').Groups[1].Value,
      'MM/dd/yyyy',
      $null
    ).ToString('yyyy-MM-dd')
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
