param($Context)

$Object1 = Invoke-RestMethod -Uri 'https://applications.it.abb.com/MKDBWCF/ASDAuthService.svc' -Method Post -Headers @{
  SOAPAction = 'MKDBWCF.ASDAuthService/IASDAuthService/ASDGetSoftwareList'
} -Body @'
<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/">
  <s:Body>
    <ASDGetSoftwareList xmlns="MKDBWCF.ASDAuthService">
      <email />
      <country
        xmlns:a="http://schemas.datacontract.org/2004/07/MKDBWCF.ExtensibleDataContract"
        xmlns:i="http://www.w3.org/2001/XMLSchema-instance">
        <a:Code>US</a:Code>
        <a:DefaultLanguage i:nil="true" />
        <a:Description i:nil="true" />
      </country>
    </ASDGetSoftwareList>
  </s:Body>
</s:Envelope>
'@ -ContentType 'text/xml; charset=utf-8'
$Object2 = $Object1.Envelope.Body.ASDGetSoftwareListResponse.ASDGetSoftwareListResult.ASDSoftwareEx.Where({ $_.Title -eq 'e-Design' }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object2.FullVersion.Release

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object2.FullVersion.InstallerUrl
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object2.FullVersion.ReleaseDate | Get-Date -Format 'yyyy-MM-dd'
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
