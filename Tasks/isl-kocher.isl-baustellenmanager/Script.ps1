param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://isl-services.info/miete/VersionService.asmx' -Method Post -Headers @{
  SOAPAction = 'http://tempuri.org/getMainVersion'
} -Body @'
<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/">
  <s:Body>
    <getMainVersion xmlns="http://tempuri.org/" xmlns:a="http://schemas.datacontract.org/2004/07/isl_StartBar.ISLService" xmlns:i="http://www.w3.org/2001/XMLSchema-instance" />
  </s:Body>
</s:Envelope>
'@ -ContentType 'text/xml; charset=utf-8'
$Object2 = $Object1.Envelope.Body.getMainVersionResponse.getMainVersionResult

# Version
$Context.CurrentState.Version = $Object2.VersionString64

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2.Path64
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = [datetime]::ParseExact($Object2.Date64, 'dd.MM.yyyy', $null).ToString('yyyy-MM-dd')
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
