#Requires -Version 7.4
Describe 'Read-only fixture catalog audit' {
  BeforeAll {
    $audit = Join-Path $PSScriptRoot 'Get-FixtureCatalogAudit.ps1'
    $previousRoot = $env:DUMPLINGS_TEST_FIXTURE_ROOT
    $env:DUMPLINGS_TEST_FIXTURE_ROOT = $TestDrive
    $payload = Join-Path $TestDrive 'literal[1].bin'
    [IO.File]::WriteAllBytes($payload, [byte[]](1, 2, 3))
    $pin = (Get-FileHash -LiteralPath $payload).Hash
    $catalog = Join-Path $TestDrive 'catalog.csv'
  }
  AfterAll { $env:DUMPLINGS_TEST_FIXTURE_ROOT = $previousRoot }
  It 'distinguishes verified bytes, missing files, unpinned observations and stale pins' {
    @(
      "RelativePath,Length,RecordedLength,RecordedSha256"
      "literal[1].bin,3,3,$pin"
      "missing.bin,3,3,$pin"
      'literal[1].bin,3,,'
      "literal[1].bin,3,3,$('A' * 64)"
      "literal[1].bin,4,3,$pin"
    ) | Set-Content -LiteralPath $catalog
    $records = @(& $audit -CatalogPath $catalog)
    $records.Status | Should -Be @('Verified', 'Missing', 'Unpinned', 'HashMismatch', 'LengthMismatch')
    $records[2].Sha256 | Should -Be $pin
    Test-Path -LiteralPath "$payload.fixture.json" | Should -BeFalse
  }
  It 'rejects a path outside the fixture root' {
    "RelativePath,Length,RecordedLength,RecordedSha256", '../outside,1,,' | Set-Content -LiteralPath $catalog
    { & $audit -CatalogPath $catalog } | Should -Throw '*escapes*'
  }
}
