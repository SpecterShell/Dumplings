param($Context)

# $Object1 = Invoke-WebRequest -Uri 'http://www.knx-gebaeudesysteme.de/sto_g/i-bus-tool/_NEW2_/ABB/UpdateDescription.xml' | Read-ResponseContent | ConvertFrom-Xml

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Get-RedirectedUrl1st -Uri 'https://search.abb.com/library/Download.aspx?DocumentID=9AKK106354A1779&Action=Launch' -Method GET | Split-Uri -LeftPart Path | ConvertTo-UnescapedUri
}

# Version
$Context.CurrentState.Version = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '(\d+(?:\.\d+){2,})').Groups[1].Value

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
