# SPDX-License-Identifier: MIT

$Global:GraphvizLegacyFeedRequests = 0
function global:Invoke-RestMethod {
  param ([uri]$Uri)
  if ($Uri.AbsoluteUri -ceq $Global:DryRunFixture.changelogUri) {
    $Global:DryRunIo.Add('changelog')
    return $Global:DryRunFixture.changelog
  }
  if ($Global:DryRunFixture.provider -or $Uri.AbsoluteUri -cne $Global:DryRunFixture.source -or
    ++$Global:GraphvizLegacyFeedRequests -ne 1) {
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
  throw 'Graphviz must use the release date from the release API.'
}
