# SPDX-License-Identifier: MIT

$Global:ChimeLegacyFeedRequests = 0
function global:Invoke-WebRequest {
  param ([uri]$Uri)
  if ($Global:DryRunFixture.provider -or $Uri.AbsoluteUri -cne $Global:DryRunFixture.source -or
    ++$Global:ChimeLegacyFeedRequests -ne 1) {
    $Global:DryRunIo.Add("Unexpected web request: $Uri")
    throw "Unexpected web request: $Uri"
  }
  $response = [Net.Http.HttpResponseMessage]::new([Net.HttpStatusCode]::OK)
  $response.RequestMessage = [Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Get, $Uri)
  $response.Content = [Net.Http.StringContent]::new($Global:DryRunFixture.feed, [Text.Encoding]::UTF8, 'text/plain')
  try { [Microsoft.PowerShell.Commands.BasicHtmlWebResponseObject]::new($response, [timespan]::FromSeconds(1), [Threading.CancellationToken]::None) }
  finally { $response.RequestMessage.Dispose(); $response.Dispose() }
}

Set-ReplayDouble Update-WinGetManifest Invoke-WinGetInstallerDownload {
  param ([uri]$Uri, [string]$DestinationPath)
  $Global:DryRunIo.Add($Uri.AbsoluteUri)
  if ($Uri.AbsoluteUri -cne $Global:DryRunFixture.url) { throw "Unexpected installer download: $Uri" }
  [IO.File]::WriteAllText($DestinationPath, $Global:DryRunFixture.body)
  @{ DestinationPath = $DestinationPath; FinalUri = $Uri.AbsoluteUri; HttpStatusCode = 200; ResponseHeaders = 'Last-Modified: Thu, 28 May 2026 01:00:00 GMT' }
}
Set-ReplayDouble Update-WinGetManifest Get-WebResponseHeader {
  $Global:DryRunIo.Add('Unexpected separate header request')
  throw 'The release date must come from the download headers.'
}
