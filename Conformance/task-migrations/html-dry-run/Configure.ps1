#Requires -Version 7.4
# SPDX-License-Identifier: MIT

# The saved changelog uses English month names, as does the actual task input.
[Globalization.CultureInfo]::CurrentCulture = [Globalization.CultureInfo]::GetCultureInfo('en-US')
$Global:DryRunPages = Join-Path $Context.RootPath 'pages'
function global:Invoke-WebRequest {
  [CmdletBinding()]
  param ([Parameter(Mandatory)][uri]$Uri)

  $file = switch -CaseSensitive ($Uri.AbsoluteUri) {
    'https://www.hp.com/us-en/solutions/client-management-solutions/download.html' { 'download' }
    'https://developers.hp.com/hp-client-management/doc/changelog' { 'changelog' }
    default { $Global:DryRunIo.Add("Unexpected request: $Uri"); throw "Unexpected HTML request: $Uri" }
  }
  $Global:DryRunIo.Add($file)
  $html = [IO.File]::ReadAllText((Join-Path $Global:DryRunPages "$file.html"))
  $response = [Net.Http.HttpResponseMessage]::new([Net.HttpStatusCode]::OK)
  $response.RequestMessage = [Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Get, $Uri)
  $response.Content = [Net.Http.StringContent]::new($html, [Text.Encoding]::UTF8, 'text/html')
  try { [Microsoft.PowerShell.Commands.BasicHtmlWebResponseObject]::new($response, [timespan]::FromSeconds(1), [Threading.CancellationToken]::None) }
  finally { $response.RequestMessage.Dispose(); $response.Dispose() }
}

Set-ReplayDouble Update-WinGetManifest Invoke-WinGetInstallerDownload {
  param ([uri]$Uri, [string]$DestinationPath)
  $Global:DryRunIo.Add('installer')
  if ($Uri.AbsoluteUri -cne $Global:DryRunFixture.url) { throw "Unexpected installer request: $Uri" }
  [IO.File]::WriteAllText($DestinationPath, $Global:DryRunFixture.body)
  @{ DestinationPath = $DestinationPath; FinalUri = $Uri.AbsoluteUri; HttpStatusCode = 200; ResponseHeaders = '' }
}
Set-ReplayDouble Update-WinGetManifest Get-WebResponseHeader {
  $Global:DryRunIo.Add('Unexpected release-date lookup')
  throw 'The release date must come from the changelog.'
}
