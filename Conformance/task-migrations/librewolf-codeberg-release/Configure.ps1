# SPDX-License-Identifier: MIT

$Global:LibreWolfLegacyFeedRequests = 0
function global:Invoke-RestMethod {
  param ([uri]$Uri)
  if ($Global:DryRunFixture.provider -or $Uri.AbsoluteUri -cne $Global:DryRunFixture.source -or
    ++$Global:LibreWolfLegacyFeedRequests -ne 1) {
    $Global:DryRunIo.Add("Unexpected REST request: $Uri")
    throw "Unexpected REST request: $Uri"
  }
  $Global:DryRunFixture.feed | ConvertFrom-Json -ErrorAction Stop
}

Set-ReplayDouble Update-WinGetManifest Invoke-WinGetInstallerDownload {
  param ([uri]$Uri, [string]$DestinationPath)
  $Global:DryRunIo.Add($Uri.AbsoluteUri)
  $entry = $Global:DryRunFixture.assets.PSObject.Properties[$Uri.AbsoluteUri]
  if (!$entry) { throw "Unexpected installer download: $Uri" }
  [IO.File]::WriteAllText($DestinationPath, $entry.Value)
  @{ DestinationPath = $DestinationPath; FinalUri = $Uri.AbsoluteUri; HttpStatusCode = 200; ResponseHeaders = '' }
}
Set-ReplayDouble Update-WinGetManifest Get-WebResponseHeader {
  $Global:DryRunIo.Add('Unexpected release-date lookup')
  throw 'LibreWolf must use the release date from Codeberg.'
}
