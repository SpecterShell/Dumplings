# SPDX-License-Identifier: MIT

$Global:DumplingsSecret['GiteeToken'] = $Global:DryRunFixture.provider ? 'offline-conflicting-global' : 'offline-gitee-test-token'
$Global:CTermLegacyFeedRequests = 0
function global:Invoke-RestMethod {
  param ([uri]$Uri, [string]$Authentication, [securestring]$Token)
  if ($Global:DryRunFixture.provider -or $Uri.AbsoluteUri -cne $Global:DryRunFixture.source -or
    ++$Global:CTermLegacyFeedRequests -ne 1 -or $Authentication -cne 'Bearer' -or !$Token -or
    [Net.NetworkCredential]::new('', $Token).Password -cne 'offline-gitee-test-token') {
    $Global:DryRunIo.Add("Unexpected REST request: $Uri")
    throw "Unexpected Gitee request: $Uri"
  }
  $Global:DryRunFixture.feed | ConvertFrom-Json -ErrorAction Stop
}

Set-ReplayDouble Update-WinGetManifest Invoke-WinGetInstallerDownload {
  param ([uri]$Uri, [string]$DestinationPath)
  $Global:DryRunIo.Add($Uri.AbsoluteUri)
  $entry = $Global:DryRunFixture
  if ($Uri.AbsoluteUri -cne $entry.url) { throw "Unexpected installer download: $Uri" }
  [IO.File]::WriteAllText($DestinationPath, $entry.body)
  @{ DestinationPath = $DestinationPath; FinalUri = $Uri.AbsoluteUri; HttpStatusCode = 200; ResponseHeaders = '' }
}
Set-ReplayDouble Update-WinGetManifest Get-WebResponseHeader {
  $Global:DryRunIo.Add('Unexpected release-date lookup')
  throw 'CTerm must use the release date from Gitee.'
}
