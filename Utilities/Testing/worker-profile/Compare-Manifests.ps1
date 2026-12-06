#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param ([Parameter(Mandatory)][string]$Run)

$ErrorActionPreference = 'Stop'
$Run = (Resolve-Path -LiteralPath $Run).ProviderPath
$measurements = Get-Content -LiteralPath (Join-Path $Run 'measurements.json') -Raw | ConvertFrom-Json
$shared = @($measurements | Where-Object Scenario -NotLike 'fresh-*')
if (!$shared.Count) { throw 'The run has no shared-worker comparison.' }
$checks = foreach ($name in $shared[0].Tasks.Where({ $_.Decision -ceq 'Updated' }).Task) {
  $reference = Join-Path $Run "fresh-$name/Outputs/WinGet/$name"
  $files = @(Get-ChildItem -LiteralPath $reference -Recurse -File -Filter '*.yaml')
  if (!$files.Count) { throw "No fresh manifests for $name." }
  foreach ($file in $files) {
    $relative = [IO.Path]::GetRelativePath($reference, $file.FullName)
    foreach ($row in $measurements.Where({ $_.Scenario -cne "fresh-$name" -and $name -in $_.Tasks.Task })) {
      $candidate = Join-Path $Run "$($row.Scenario)/Outputs/WinGet/$name" $relative
      if (![Linq.Enumerable]::SequenceEqual[byte]([IO.File]::ReadAllBytes($file.FullName), [IO.File]::ReadAllBytes($candidate))) {
        throw "Manifest bytes differ: $candidate"
      }
      [ordered]@{ Scenario = $row.Scenario; Task = $name; Manifest = $relative.Replace('\', '/'); Sha256 = (Get-FileHash -LiteralPath $candidate).Hash }
    }
  }
}
$path = Join-Path $Run 'manifest-parity.json'
ConvertTo-Json -InputObject @($checks) -Depth 5 | Set-Content -LiteralPath $path
Write-Output "$(@($checks).Count) manifest comparisons matched. Evidence: $path"
