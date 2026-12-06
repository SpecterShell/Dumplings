param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://shop.sia.ch/Secure_Webservice/sr2Stammdaten.svc' -Method Post -Headers @{
  SOAPAction = '"http://tempuri.org/Isr2Stammdaten/GetVersionInfoSecureReader"'
} -Body @'
<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/">
  <s:Body>
    <GetVersionInfoSecureReader xmlns="http://tempuri.org/">
      <aOS></aOS>
      <aCurrent_Version></aCurrent_Version>
      <returnMsg />
    </GetVersionInfoSecureReader>
  </s:Body>
</s:Envelope>
'@ -ContentType 'text/xml; charset=utf-8'
$Object2 = $Object1.Envelope.Body.GetVersionInfoSecureReaderResponse.GetVersionInfoSecureReaderResult

# Version
$Context.CurrentState.Version = "$($Object2._Version._Major).$($Object2._Version._Minor).$($Object2._Version._Build).$($Object2._Version._Revision)"

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object2._Url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
