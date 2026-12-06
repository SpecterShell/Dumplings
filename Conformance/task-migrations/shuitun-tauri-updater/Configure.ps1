# SPDX-License-Identifier: MIT

Import-Module PowerHTML -RequiredVersion 0.2.0 -Global -ErrorAction Stop
$Global:ShuitunLegacyFeedRequests = 0
function global:Invoke-RestMethod {
  param ([uri]$Uri)
  if ($Global:DryRunFixture.provider -or $Uri.AbsoluteUri -cne $Global:DryRunFixture.source -or
    ++$Global:ShuitunLegacyFeedRequests -ne 1) {
    $Global:DryRunIo.Add("Unexpected REST request: $Uri")
    throw "Unexpected REST request: $Uri"
  }
  $Global:DryRunFixture.feed | ConvertFrom-Json -ErrorAction Stop
}

Set-ReplayDouble Update-WinGetManifest Invoke-WinGetInstallerDownload {
  param ([uri]$Uri, [string]$DestinationPath)
  $Global:DryRunIo.Add($Uri.AbsoluteUri)
  if ($Uri.AbsoluteUri -cne $Global:DryRunFixture.url) { throw "Unexpected installer download: $Uri" }
  [IO.File]::WriteAllText($DestinationPath, $Global:DryRunFixture.body)
  @{ DestinationPath = $DestinationPath; FinalUri = $Uri.AbsoluteUri; HttpStatusCode = 200; ResponseHeaders = '' }
}
Set-ReplayDouble Update-WinGetManifest Get-WebResponseHeader {
  $Global:DryRunIo.Add('Unexpected release-date lookup')
  throw 'Shuitun must use the release date from the feed.'
}
