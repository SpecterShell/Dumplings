#Requires -Version 7.4
# SPDX-License-Identifier: MIT

# The persisted request fingerprint uses the fixture's user agent.
$Global:WinGetUserAgent = $Global:DryRunFixture.userAgent
$winGetUpdateModule = (Get-Command -Name Update-WinGetManifest -ErrorAction Ignore).Module
if ($winGetUpdateModule) { & $winGetUpdateModule { param($Value) $script:WinGetUserAgent = $Value } $Global:DryRunFixture.userAgent }
function global:Read-ProductVersionFromExe ($Path) {
  $Global:DryRunIo.Add('ReadVersion')
  $body = [IO.File]::ReadAllText($Path)
  if ($body -cne $Global:DryRunFixture.body) { throw 'Unexpected version-reader input.' }
  $body.Split(':')[0]
}
Set-ReplayDouble Get-PackageTaskInstallerUpdate Get-WinGetWinINetResponseHeader {
  param ([uri]$Uri, [string]$Method, [string]$UserAgent)
  $fixture = $Global:DryRunFixture
  if ($Uri.AbsoluteUri -cne $fixture.url -or $Method -cne 'GET' -or $UserAgent -cne $fixture.userAgent) {
    throw "Unexpected validator request: $Method $Uri ($UserAgent)"
  }
  $Global:DryRunIo.Add('Probe')
  @{ StatusCode = 200; Headers = @{ ETag = $fixture.etag }; RequestUri = $Uri.AbsoluteUri }
}
Set-ReplayDouble Get-PackageTaskInstallerUpdate Invoke-WinGetInstallerDownload {
  param ([uri]$Uri, [string]$DestinationPath)
  $fixture = $Global:DryRunFixture
  if ($Uri.AbsoluteUri -cne $fixture.url) { throw "Unexpected download: $Uri" }
  $Global:DryRunIo.Add('Download')
  [IO.File]::WriteAllText($DestinationPath, $fixture.body)
  @{ DestinationPath = $DestinationPath; FinalUri = $Uri.AbsoluteUri; HttpStatusCode = 200; ResponseHeaders = "ETag: $($fixture.etag)" }
}
Set-ReplayDouble Update-WinGetManifest Invoke-WinGetInstallerDownload { throw 'Manifest update must reuse the tracked installer.' }
Set-ReplayDouble Update-WinGetManifest Get-WebResponseHeader {
  param ([uri]$Uri)
  if ($Uri.AbsoluteUri -cne $Global:DryRunFixture.url) { throw "Unexpected release-date request: $Uri" }
  $Global:DryRunIo.Add('ReleaseDate')
  @{ Headers = @{ 'Last-Modified' = 'Thu, 15 Jan 2026 12:00:00 GMT' } }
}
