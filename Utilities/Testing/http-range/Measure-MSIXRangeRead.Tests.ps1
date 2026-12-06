#Requires -Version 7.4
# SPDX-License-Identifier: MIT

Describe 'MSIX range-read experiment' {
  BeforeEach {
    $path = Join-Path $TestDrive 'fixture.msix'
    $zip = [IO.Compression.ZipFile]::Open($path, 'Create')
    try {
      foreach ($name in 'AppxManifest.xml', 'large.bin', 'AppxSignature.p7x') {
        $entry = $zip.CreateEntry($name, 'NoCompression').Open()
        try {
          if ($name -eq 'large.bin') { $entry.Write([byte[]]::new(4MB)) }
          else { $entry.Write([Text.Encoding]::UTF8.GetBytes($name)) }
        } finally { $entry.Dispose() }
      }
    } finally { $zip.Dispose() }
    @{ Length = (Get-Item $path).Length; Sha256 = (Get-FileHash $path).Hash } | ConvertTo-Json | Set-Content "$path.fixture.json"
  }
  AfterEach { Remove-Item -LiteralPath $path, "$path.fixture.json" }

  It 'reads metadata without reading the intervening stored payload or contacting a server' {
    $result = & "$PSScriptRoot/Measure-MSIXRangeRead.ps1" -Path $path
    $result.Ranges | Should -Be 2
    $result.PlannedBodyBytes | Should -BeLessThan 196608
    $result.MetadataEntryHashes.Count | Should -Be 2
    $result.Replay | Should -BeExactly 'NotRequested'
    $result.MatchedBytes | Should -Be 0
  }
  It 'rejects a full-file hash mismatch even when the selected entries are untouched' {
    $file = [IO.File]::OpenWrite($path)
    try { $file.Position = 1MB; $file.WriteByte(1) } finally { $file.Dispose() }
    { & "$PSScriptRoot/Measure-MSIXRangeRead.ps1" -Path $path } | Should -Throw '*does not match its pin*'
  }
}
