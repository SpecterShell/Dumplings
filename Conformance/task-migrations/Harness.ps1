#Requires -Version 7.4

function Get-ReplayCaptureFingerprint([string]$Directory, [string]$Root, [string[]]$AdditionalFiles = @()) {
  $files = @(
    "$Directory/Replay.ps1"
    "$Directory/Capture.ps1"
    "$PSScriptRoot/Harness.ps1"
    "$Root/Core/Libraries/TaskProviders.psm1"
    "$Root/Core/Libraries/Framework.psm1"
    "$Root/Core/Assets/Framework.cs"
  ) + $AdditionalFiles
  $hashes = [ordered]@{}
  foreach ($file in Get-Item -LiteralPath $files) {
    $hashes[[IO.Path]::GetRelativePath($Directory, $file.FullName)] = (Get-FileHash -LiteralPath $file.FullName).Hash
  }
  $hashes
}

function Assert-ReplayFixtureIntegrity($Oracle, $Inputs, [string[]]$CaptureCode = @()) {
  # Older indices recorded capture code alongside fixture inputs. A new harness
  # may read those oracles, but the fixture paths and hashes must still match.
  $expected = $Oracle['inputs'].DeepClone()
  foreach ($path in $CaptureCode) { $null = $expected.Remove($path) }
  if (![System.Text.Json.Nodes.JsonNode]::DeepEquals($expected, [System.Text.Json.Nodes.JsonNode]::Parse(($Inputs | ConvertTo-Json)))) {
    throw 'Frozen replay inputs changed. Use the fixture revision recorded by the oracle.'
  }
}
