# SPDX-License-Identifier: MIT

# The legacy REST response exposes the item nodes directly, not a document wrapper.
Import-Module PowerHTML -RequiredVersion 0.2.0 -Global -ErrorAction Stop
$Global:Mp3tagLegacyFeedRequests = 0
function global:Invoke-RestMethod {
  param ([uri]$Uri)
  if ($Global:DryRunFixture.provider -or $Uri.AbsoluteUri -cne 'https://download.mp3tag.de/versions.xml' -or
    ++$Global:Mp3tagLegacyFeedRequests -ne 1) {
    $Global:DryRunIo.Add("Unexpected REST request: $Uri")
    throw "Unexpected REST request: $Uri"
  }
  ([xml]$Global:DryRunFixture.feed).rss.channel.item
}

function global:Invoke-WebRequest {
  param ([uri]$Uri)
  if ($Uri.AbsoluteUri -cne 'https://www.mp3tag.de/en/changelog.html') {
    $Global:DryRunIo.Add("Unexpected web request: $Uri")
    throw "Unexpected web request: $Uri"
  }
  $Global:DryRunIo.Add('changelog')
  $response = [Net.Http.HttpResponseMessage]::new([Net.HttpStatusCode]::OK)
  $response.RequestMessage = [Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Get, $Uri)
  $response.Content = [Net.Http.StringContent]::new($Global:DryRunFixture.changelog, [Text.Encoding]::UTF8, 'text/html')
  try { [Microsoft.PowerShell.Commands.BasicHtmlWebResponseObject]::new($response, [timespan]::FromSeconds(1), [Threading.CancellationToken]::None) }
  finally { $response.RequestMessage.Dispose(); $response.Dispose() }
}

Set-ReplayDouble Update-WinGetManifest Invoke-WinGetInstallerDownload {
  param ([uri]$Uri, [string]$DestinationPath)
  $Global:DryRunIo.Add($Uri.AbsoluteUri)
  $asset = $Global:DryRunFixture.assets.PSObject.Properties[$Uri.AbsoluteUri]
  if (!$asset) { throw "Unexpected installer download: $Uri" }
  [IO.File]::WriteAllText($DestinationPath, $asset.Value)
  @{ DestinationPath = $DestinationPath; FinalUri = $Uri.AbsoluteUri; HttpStatusCode = 200; ResponseHeaders = '' }
}
Set-ReplayDouble Update-WinGetManifest Get-WebResponseHeader {
  $Global:DryRunIo.Add('Unexpected release-date lookup')
  throw 'The release date must come from the appcast or changelog.'
}
