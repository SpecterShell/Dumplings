#Requires -Version 7.4
$root = (Resolve-Path "$PSScriptRoot/../../..").Path
$evidence = "$root/Sandbox/Evidence/direct-tracking"
$applied = @{
  'Adobe.CreativeCloud/Script.ps1'      = 'API version keys the reader; date-suffixed GET is tracked under the unchanged manifest URL. Offline replay passed.'
  'Huya.Huya/Script.ps1'                = 'HEAD CRC64 with separately verified historical installer SHA256; offline replay passed.'
  'Polyv.PolyvLiveCommunity/Script.ps1' = 'HEAD CRC64 with separately verified historical installer SHA256; offline replay passed.'
  'Xink.XinkClientAD/Script.ps1'        = 'Local SHA256 with index-only legacy mapping; offline replay passed.'
}
$rows = foreach ($entry in Import-Csv "$evidence/baseline.csv") {
  $file = $entry.File
  $path = "$evidence/originals/$file"
  if ((Get-FileHash -LiteralPath $path -ErrorAction Stop).Hash -ne $entry.Before) { throw "Snapshot mismatch: $file" }
  $source = Get-Content -LiteralPath $path -Raw
  $lastState = 'LastState\s*(?:\.|\[\s*[''"])'
  if (!$applied.ContainsKey($file) -and (
      $entry.Tracking -eq 'True' -or
      $source -match "${lastState}(?:ETag|Last-?Modified|Content-?Length)" -or
      ($file -notmatch '^(?:ByteDance\.tosutil|Oracle\.JDK\.(?:25|27))/' -and
      ($file -match '^(?:PulseHD\.PulseHD|Vita3K\.Vita3K)/' -or
      $source -notmatch '(?m)^\s*\$this\.CurrentState\.Hash\s*=|Get-FileHash'))
    )) { continue }
  $disposition = 'Held'
  $reason = switch -Regex ($file) {
    '^Altova\.' {
      if ($source -match 'WinGetNewPackageIdentifier') { 'Remote x-amz-meta-sha256 is not installer SHA evidence. Preserve nested CAB/MSI extraction and year-specific destination and PackageName phase.' }
      else { 'Remote x-amz-meta-sha256 is not installer SHA evidence. Preserve nested CAB/MSI extraction and per-installer ProductCode enrichment.' }
      break
    }
    '^ByteDance\.tosutil/' { 'Remote .sha256sum sidecar gates download. Hash mode would lose this fast path; Header mode would need a verified sidecar-to-file binding before persisting validator evidence.'; break }
    '^Oracle\.JDK\.(25|27)/' { 'Checks a mutable download alias but publishes a versioned archive URL; byte identity across the two requests is not established.'; break }
    default {
      if ($applied.ContainsKey($file)) { $disposition = 'Applied'; $applied[$file] }
      elseif ($source -match 'WinGetNewPackageIdentifier|WinGetTarget') { 'Custom submission destination; phase and routing parity not verified.' }
      else {
        $statePath = "$root/Tasks/$(Split-Path $file -Parent)/State.yaml"
        $state = if (Test-Path -LiteralPath $statePath) {
          $value = Get-Content -LiteralPath $statePath -Raw
          if ($value.Trim() -match '^Log_[\w.-]+\.yaml$') { Get-Content -LiteralPath (Join-Path (Split-Path $statePath) $value.Trim()) -Raw -ErrorAction SilentlyContinue }
          else { $value }
        }
        if ($state -notmatch '(?m)^\s*InstallerSha256:\s*[''"]?[a-fA-F0-9]{64}\b') { 'No verified historical installer SHA256 in active state. First verification could submit unchanged bytes as a rebuild.' }
        elseif ($source -match '7z\.exe|Expand-Archive|Expand-M[-\w]+') { 'Archive selection, reader, and cache parity not replayed.' }
        else { 'Direct checksum signal; request, artifact mapping, or release policy not replayed.' }
      }
    }
  }
  [pscustomobject]@{ File = $file; Disposition = $disposition; Reason = $reason }
}
$rows = @($rows) + @(foreach ($file in $applied.Keys) {
    if ($file -notin $rows.File) {
      [pscustomobject]@{ File = $file; Disposition = 'Applied'; Reason = $applied[$file] }
    }
  })
$null = New-Item "$evidence/hash" -ItemType Directory -Force
$rows = $rows | Sort-Object File -Unique
$rows | Export-Csv "$evidence/hash/report.csv" -NoTypeInformation
$rows | Group-Object Disposition | Select-Object Name, Count
