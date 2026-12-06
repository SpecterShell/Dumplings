param($Context)

$HttpClient = [System.Net.Http.HttpClient]::new()

# EXE
$HttpRequest = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::Get, 'https://service.nospamproxy.de/file/OutlookAddinSetup')
$HttpResponse = $HttpClient.Send($HttpRequest, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead)
$VersionEXE = [regex]::Match($HttpResponse.Content.Headers.ContentDisposition.FileName, '(\d+(?:\.\d+)+)').Groups[1].Value
$HttpRequest.Dispose()
$HttpResponse.Dispose()

# MSI
$HttpRequest = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::Get, 'https://service.nospamproxy.de/file/OutlookAddinSetupMSI')
$HttpResponse = $HttpClient.Send($HttpRequest, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead)
$VersionMSI = [regex]::Match($HttpResponse.Content.Headers.ContentDisposition.FileName, '(\d+(?:\.\d+)+)').Groups[1].Value
$HttpRequest.Dispose()
$HttpResponse.Dispose()

if ($VersionEXE -ne $VersionMSI) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: EXE: ${VersionEXE}, MSI: ${VersionMSI}"
  return
}

# Version
$Context.CurrentState.Version = $VersionEXE
$ShortVersion = $Context.CurrentState.Version.Split('.')[0..1] -join '.'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerType = 'burn'
  InstallerUrl  = "https://service.nospamproxy.de/file/OutlookAddinSetup/${ShortVersion}"
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerType       = 'zip'
  NestedInstallerType = 'wix'
  InstallerUrl        = "https://service.nospamproxy.de/file/OutlookAddinSetupMSI/${ShortVersion}"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
