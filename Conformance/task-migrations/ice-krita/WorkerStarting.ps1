#Requires -Version 7.4
param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

. "$PSScriptRoot/FeedWorker.ps1" -Context $Context

# Krita prepares the installer before registration to read its distinct WinGet version.
Set-FeedBoundary Get-TempFile Invoke-WebRequest {
  [CmdletBinding()]
  param ([uri]$Uri, [string]$OutFile)
  $fixture = $global:IceFeedReplay.Plan.Binary
  if ($Uri.AbsoluteUri -cne $fixture.Url) { throw "Unexpected Krita installer: $Uri" }
  [IO.File]::WriteAllText($OutFile, "fixture:$Uri")
  $global:IceFeedReplay.Requests.Add('Krita installer download')
}

function global:Read-ProductVersionFromExe {
  [CmdletBinding()]
  param ([Parameter(Mandatory, ValueFromPipeline)][string]$Path)
  process {
    $fixture = $global:IceFeedReplay.Plan.Binary
    if ([IO.File]::ReadAllText($Path) -cne "fixture:$($fixture.Url)") { throw 'Unexpected Krita PE fixture.' }
    $global:IceFeedReplay.Requests.Add('Krita installer version read')
    $fixture.Version
  }
}

Set-FeedBoundary Update-WinGetManifest Invoke-WinGetInstallerDownload {
  [CmdletBinding()]
  param ([uri]$Uri, [string]$DestinationPath)
  $global:IceFeedReplay.Denied.Add("Duplicate Krita installer download $Uri")
  throw "Krita's manifest must reuse the prepared installer: $Uri"
}
