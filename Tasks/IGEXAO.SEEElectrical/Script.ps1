param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://www.ige-xao.com/en-uk/trials/see-electrical/'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $Object1.Links.Where({ try { $_.outerHTML -match 'alt="Download"' } catch {} })[0].href
}

$HttpClient = [System.Net.Http.HttpClient]::new()
$HttpRequest = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::Get, $Context.CurrentState.Installer[0].InstallerUrl)
$HttpResponse = $HttpClient.Send($HttpRequest, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead)

# Version
$Context.CurrentState.Version = [regex]::Match(($HttpResponse.Content.Headers.ContentDisposition.FileName | ConvertTo-UnescapedUri), '(\d+(?:\.\d+)+)').Groups[1].Value

$HttpRequest.Dispose()
$HttpResponse.Dispose()

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
