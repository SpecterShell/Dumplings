# SPDX-License-Identifier: MIT

Set-ReplayDouble Update-WinGetManifest Invoke-WinGetInstallerDownload {
  param ([uri]$Uri, [string]$DestinationPath)
  $fixture = $Global:DryRunFixture
  if ($Uri.AbsoluteUri -cne ([uri]$fixture.url).AbsoluteUri) { throw "Unexpected installer download: $Uri" }
  $Global:DryRunIo.Add('Download')
  [IO.File]::WriteAllText($DestinationPath, "ordinary-sample:$($fixture.task)")
  @{ DestinationPath = $DestinationPath; FinalUri = [string]$Uri; HttpStatusCode = 200; ResponseHeaders = 'Last-Modified: Tue, 01 Dec 2026 06:45:00 GMT' }
}
Set-ReplayDouble Update-WinGetManifest Get-WebResponseHeader { throw 'Adobe must use its feed release date.' }
