param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://miktex.org/download' | ConvertFrom-Html

# Installer
$Context.CurrentState.Installer += $Installer = [ordered]@{
  Architecture = 'x64'
  InstallerUrl = [uri]::new([uri]'https://miktex.org', $Object1.SelectSingleNode('//div[@id="basic"]//a[contains(@href, ".exe")]').Attributes['href'].Value).AbsoluteUri
}

# Version
$Context.CurrentState.Version = [regex]::Match($Installer.InstallerUrl, 'miktex-(\d+(?:\.\d+)+)').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [datetime]::ParseExact($Object1.SelectSingleNode('//div[@id="basic"]//div[@class="row" and contains(./div[1], "Date")]/div[2]').InnerText, 'MM/dd/yyyy', $null).ToString('yyyy-MM-dd')
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
