#Requires -Version 7.4
<#
.SYNOPSIS
  Hash each catalogued fixture from disk without downloading, running or modifying it.
.PARAMETER CatalogPath
  CSV containing RelativePath, Length, RecordedLength and RecordedSha256. Length is the
  observed baseline length. RecordedLength and RecordedSha256 may be absent for unpinned media.
.OUTPUTS
  One record per catalog row. Only Verified matches an existing pin. Observed hashes
  for Unpinned files are candidates for provenance review, never automatically adopted.
#>
[CmdletBinding()]
param ([string]$CatalogPath = "$PSScriptRoot/../../Utilities/Testing/Data/fixture-catalog.csv")

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/../../Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1"
$rows = @(Import-Csv -LiteralPath $CatalogPath)
if (!$rows.Count) { throw 'The fixture catalog is empty.' }
foreach ($column in 'RelativePath', 'Length', 'RecordedLength', 'RecordedSha256') {
  if ($column -cnotin $rows[0].PSObject.Properties.Name) { throw "Missing fixture catalog column: $column" }
}
foreach ($row in $rows) {
  $path = Resolve-DumplingsTestFixturePath -RelativePath $row.RelativePath
  $pin = $row.RecordedSha256
  if ($pin -and $pin -notmatch '\A[0-9a-f]{64}\z') { throw "Invalid SHA-256 pin for '$($row.RelativePath)'." }
  $length = $hash = $null
  $status = if (!(Test-Path -LiteralPath $path -PathType Leaf)) {
    'Missing'
  } else {
    $length = (Get-Item -LiteralPath $path).Length
    # Read the bytes even on a length mismatch so the report identifies the observed artifact.
    $hash = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
    if (($row.Length -and $length -ne [long]$row.Length) -or ($row.RecordedLength -and $length -ne [long]$row.RecordedLength)) { 'LengthMismatch' }
    elseif (!$pin) { 'Unpinned' }
    elseif ($hash -ne $pin) { 'HashMismatch' }
    else { 'Verified' }
  }
  [pscustomobject]@{ RelativePath = $row.RelativePath; Status = $status; Length = $length; Sha256 = $hash; RecordedSha256 = $pin }
}
