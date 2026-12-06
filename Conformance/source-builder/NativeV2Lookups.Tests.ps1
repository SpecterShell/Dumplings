#Requires -Version 7.4
# SPDX-License-Identifier: MIT

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Pester passes container parameters to the test block.')]
param ([string]$BuilderPath, [string]$WinGetUtilPath)

Describe 'C# WinGetUtil vs Rust v2 index lookups' -Tag Offline {
  It 'agrees on latest versions, shared commands and product codes before and after removal' {
    if (!$IsWindows -or !$BuilderPath -or !$WinGetUtilPath) {
      Set-ItResult -Skipped -Because 'On Windows, pass BuilderPath and WinGetUtilPath to New-PesterContainer.'
      return
    }
    . (Join-Path $PSScriptRoot 'Support/SourceBuilderTest.ps1')
    $builder = (Get-Item -LiteralPath $BuilderPath -ErrorAction Stop).FullName
    $library = (Get-Item -LiteralPath $WinGetUtilPath -ErrorAction Stop).FullName
    $dotnet = (Get-Command dotnet -CommandType Application -ErrorAction Stop).Source
    $sqlite = (Get-Command sqlite3 -CommandType Application -ErrorAction Stop).Source
    $repo = (New-Item -ItemType Directory "$TestDrive/repo").FullName
    $state = (New-Item -ItemType Directory "$TestDrive/state").FullName
    $artifacts = Join-Path $TestDrive 'artifacts'
    $project = Join-Path $PSScriptRoot 'Planner.Conformance.csproj'
    $build = Invoke-SourceBuilderTestTool $dotnet @('build', $project, '-c', 'Release', '--artifacts-path', $artifacts) $repo -PassThru
    if ($build.ExitCode) { throw "Could not build the C# probe:`n$($build.StdOut)`n$($build.StdErr)" }
    $probe = (Get-Item -LiteralPath "$artifacts/bin/Planner.Conformance/release/Planner.Conformance.dll" -ErrorAction Stop).FullName

    Write-Information "Rust: $((Invoke-SourceBuilderTestTool $builder @('--version') $repo).Trim()); SHA-256 $((Get-FileHash -LiteralPath $builder).Hash)" -InformationAction Continue
    Write-Information "WinGetUtil: $((Get-Item -LiteralPath $library).VersionInfo.FileVersion); SHA-256 $((Get-FileHash -LiteralPath $library).Hash)" -InformationAction Continue

    $package = 'Example.QueryProbe'
    $neighbor = 'Example.QueryNeighbor'
    $fixtures = Join-Path $PSScriptRoot 'fixtures/query-v2'
    $inputRoot = Join-Path $repo 'manifests/e/Example'
    $earlier = Join-Path $inputRoot 'QueryProbe/1.2.0'
    $later = Join-Path $inputRoot 'QueryProbe/1.10.0'
    $other = Join-Path $inputRoot 'QueryNeighbor/1.0.0'
    $null = New-Item -ItemType Directory -Path $earlier, $later, $other
    Copy-Item -LiteralPath "$fixtures/earlier.yaml" -Destination "$earlier/$package.yaml"
    Copy-Item -LiteralPath "$fixtures/later.yaml" -Destination "$later/$package.yaml"
    Copy-Item -LiteralPath "$fixtures/neighbor.yaml" -Destination "$other/$neighbor.yaml"

    $query = @'
SELECT 'latest|' || id || '|' || latest_version || '|' || name AS item FROM packages
UNION ALL
SELECT 'command|' || c.command || '|' || p.id
  FROM commands2 AS c JOIN commands2_map AS m ON c.rowid = m.command JOIN packages AS p ON m.package = p.rowid
UNION ALL
SELECT 'product|' || c.productcode || '|' || p.id
  FROM productcodes2 AS c JOIN packages AS p ON c.package = p.rowid
ORDER BY item COLLATE BINARY;
'@

    $expectedAfterRemoval = @(
      "command|old-beacon|$package"
      "command|shared-beacon|$package"
      "command|shared-beacon|$neighbor"
      "latest|$neighbor|1.0.0|Beacon Neighbor"
      "product|{11111111-1111-1111-1111-111111111111}|$package"
      "product|{33333333-3333-3333-3333-333333333333}|$neighbor"
    )

    foreach ($phase in 'initial', 'after-removal') {
      [string[]]$expected = @($expectedAfterRemoval)
      if ($phase -eq 'initial') {
        $expected += @(
          "command|new-beacon|$package"
          "latest|$package|1.10.0|Beacon Viewer"
          "product|{22222222-2222-2222-2222-222222222222}|$package"
        )
      } else {
        Remove-Item -LiteralPath "$later/$package.yaml" -ErrorAction Stop
        $expected += "latest|$package|1.2.0|Beacon Legacy"
      }
      [Array]::Sort($expected, [StringComparer]::Ordinal)

      $null = Invoke-SourceBuilderTestTool $builder @('build', '--repo-dir', $repo, '--state-dir', $state, '--backend', 'rust', '--index-version', 'v2') $repo
      $status = Invoke-SourceBuilderTestTool $builder @('status', '--state-dir', $state, '--json') $repo | ConvertFrom-Json -AsHashtable
      $status.last_staged_index_version | Should -BeExactly 'v2'
      $status.last_published_build_id | Should -BeNullOrEmpty
      $rustStage = Join-Path $state "staging/build-$($status.last_staged_build_id)"
      $original = (Get-StagedFileFingerprint $rustStage) -join "`n"
      $nativeStage = Join-Path $TestDrive "native-$phase"
      $null = Invoke-SourceBuilderTestTool $dotnet @($probe, 'native-v2', $library, $rustStage, $nativeStage) $repo
      ((Get-StagedFileFingerprint $rustStage) -join "`n") | Should -BeExactly $original -Because $phase

      foreach ($index in "$rustStage/index-publish.db", "$nativeStage/index.db") {
        (Invoke-SourceBuilderTestTool $sqlite @('-batch', '-readonly', $index, 'PRAGMA integrity_check;') $repo).Trim() | Should -BeExactly 'ok'
        $rows = (Invoke-SourceBuilderTestTool $sqlite @('-batch', '-readonly', $index, $query) $repo).Trim() -split '\r?\n'
        ($rows -join "`n") | Should -BeExactly ($expected -join "`n") -Because "$phase / $index"
      }
      Write-Information "$phase : matched $($expected.Count) exact lookup rows in both indexes." -InformationAction Continue
    }
  }
}
