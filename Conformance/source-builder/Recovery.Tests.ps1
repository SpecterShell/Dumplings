#Requires -Version 7.4
# SPDX-License-Identifier: MIT

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Pester passes container parameters to the test block.')]
param ([string]$BuilderPath)

Describe 'WinGet source builder rejection and recovery' -Tag Offline {
  It 'preserves the last good v2 stage on malformed input and applies both changes after repair' {
    if (!$BuilderPath) {
      Set-ItResult -Skipped -Because 'Pass a local builder executable with New-PesterContainer -Data @{ BuilderPath = ... }.'
      return
    }
    . (Join-Path $PSScriptRoot 'Support/SourceBuilderTest.ps1')
    $builder = (Get-Item -LiteralPath $BuilderPath -ErrorAction Stop).FullName
    $sqlite = (Get-Command sqlite3 -CommandType Application -ErrorAction Stop).Source
    $repo = (New-Item -ItemType Directory "$TestDrive/repo").FullName
    $state = (New-Item -ItemType Directory "$TestDrive/state").FullName
    $gold = Get-Content -LiteralPath "$PSScriptRoot/incremental.v1.json" -Raw | ConvertFrom-Json -AsHashtable
    $snapshots = Get-Content -LiteralPath "$PSScriptRoot/normalized-snapshots.v1.json" -Raw | ConvertFrom-Json -AsHashtable
    $id = $gold.packageIdentifier
    $oldVersion = '1.02.0'
    $newVersion = '2.0.0'
    $packageRoot = Join-Path $repo 'manifests/e/Example/BuilderGate'
    $null = New-Item -ItemType Directory -Path "$packageRoot/$oldVersion", "$packageRoot/$newVersion"
    $oldManifest = "$packageRoot/$oldVersion/$id.yaml"
    $newManifest = "$packageRoot/$newVersion/$id.yaml"
    $queuePath = Join-Path $state 'validation-queue.json'
    $build = @('build', '--repo-dir', $repo, '--state-dir', $state, '--backend', 'rust', '--index-version', 'v2')
    $status = @('status', '--state-dir', $state, '--json')
    $verify = @('verify', 'staged', '--state-dir', $state, '--json')
    $show = @('show', 'package', '--state-dir', $state, $id, '--json')

    Copy-Item -LiteralPath "$PSScriptRoot/fixtures/initial.yaml" -Destination $oldManifest
    $null = Invoke-SourceBuilderTestTool $builder $build $repo
    $initial = Invoke-SourceBuilderTestTool $builder $status $repo | ConvertFrom-Json -AsHashtable
    $initial.last_staged_build_id | Should -BeGreaterThan 0
    $initial.current_counts.versions | Should -Be 1
    $workingBefore = Invoke-SourceBuilderTestTool $builder $show $repo
    $stage = Join-Path $state "staging/build-$($initial.last_staged_build_id)"
    $bytesBefore = (Get-StagedFileFingerprint $stage) -join "`n"
    $bytesBefore | Should -Match 'index-publish\.db:'
    $bytesBefore | Should -Match 'versionData\.mszyml:'
    $queueBefore = (Get-FileHash -LiteralPath $queuePath).Hash

    Copy-Item -LiteralPath "$PSScriptRoot/fixtures/edited.yaml" -Destination $oldManifest -Force
    [IO.File]::WriteAllText($newManifest, "PackageIdentifier: $id`nPackageVersion: [broken`n")
    $failure = Invoke-SourceBuilderTestTool $builder $build $repo -PassThru
    $failure.ExitCode | Should -Not -Be 0
    $diagnostic = "$($failure.StdOut)`n$($failure.StdErr)"
    $diagnostic.Replace('\', '/') | Should -Match ([regex]::Escape("$newVersion/$id.yaml"))
    $afterFailure = Invoke-SourceBuilderTestTool $builder $status $repo | ConvertFrom-Json -AsHashtable
    $afterFailure.last_staged_build_id | Should -Be $initial.last_staged_build_id
    $afterFailure.current_counts.versions | Should -Be 1
    $afterFailure.current_counts.published_files | Should -Be 0
    $afterFailure.last_published_build_id | Should -BeNullOrEmpty
    (Invoke-SourceBuilderTestTool $builder $show $repo) | Should -BeExactly $workingBefore
    ((Get-StagedFileFingerprint $stage) -join "`n") | Should -BeExactly $bytesBefore
    (Get-FileHash -LiteralPath $queuePath).Hash | Should -BeExactly $queueBefore
    Write-Information "Rejected invalid YAML (exit $($failure.ExitCode)); stage $($initial.last_staged_build_id), files and queue unchanged." -InformationAction Continue

    Copy-Item -LiteralPath "$PSScriptRoot/fixtures/next.yaml" -Destination $newManifest -Force
    $null = Invoke-SourceBuilderTestTool $builder $build $repo
    $recovered = Invoke-SourceBuilderTestTool $builder $verify $repo | ConvertFrom-Json -AsHashtable
    $recovered.build_id | Should -BeGreaterThan $initial.last_staged_build_id
    $recovered.stage_root_exists | Should -BeTrue
    $recovered.publish_db_exists | Should -BeTrue
    $recovered.tracked_manifest_count | Should -Be 2
    $recovered.tracked_package_count | Should -Be 1
    $recovered.missing_manifests | Should -BeNullOrEmpty
    $recovered.missing_package_files | Should -BeNullOrEmpty
    ((Get-StagedFileFingerprint $stage) -join "`n") | Should -BeExactly $bytesBefore

    $recoveredStage = Join-Path $state "staging/build-$($recovered.build_id)"
    foreach ($fixture in 'edited.yaml', 'next.yaml') {
      $expected = $snapshots[$fixture]
      $manifest = Join-Path $recoveredStage $expected.publishedManifestRelativePath
      (Get-FileHash -LiteralPath $manifest).Hash.ToLowerInvariant() | Should -BeExactly $expected.publishedManifestSha256
    }
    $queue = Get-Content -LiteralPath $queuePath -Raw | ConvertFrom-Json -AsHashtable -NoEnumerate
    $queue.Count | Should -Be 1
    $queue[0].package_version | Should -BeExactly $newVersion
    $queue[0].reason | Should -BeExactly 'added'
    $queue[0].installer.installer_sha256 | Should -BeExactly $gold.installerIdentitySha256[$newVersion]

    $index = Join-Path $recoveredStage 'index-publish.db'
    (Invoke-SourceBuilderTestTool $sqlite @('-batch', '-readonly', $index, 'PRAGMA integrity_check;') $repo).Trim() | Should -BeExactly 'ok'
    $rows = @(Invoke-SourceBuilderTestTool $sqlite @('-batch', '-readonly', '-json', $index, 'SELECT id, name, latest_version, lower(hex(hash)) AS sidecar_sha256 FROM packages;') $repo | ConvertFrom-Json)
    $rows.Count | Should -Be 1
    $rows[0].id | Should -BeExactly $id
    $rows[0].name | Should -BeExactly 'Builder Gate Next'
    $rows[0].latest_version | Should -BeExactly $newVersion
    $sidecars = @(Get-ChildItem -LiteralPath "$recoveredStage/packages" -Filter 'versionData.mszyml' -File -Recurse)
    $sidecars.Count | Should -Be 1
    (Get-FileHash -LiteralPath $sidecars[0].FullName).Hash.ToLowerInvariant() | Should -BeExactly $rows[0].sidecar_sha256
    $afterRecovery = Invoke-SourceBuilderTestTool $builder $status $repo | ConvertFrom-Json -AsHashtable
    $afterRecovery.current_counts.published_files | Should -Be 0
    $afterRecovery.last_published_build_id | Should -BeNullOrEmpty
    Write-Information "Recovered in stage $($recovered.build_id); SQLite and sidecar verified, latest $newVersion, queued $($queue.Count)." -InformationAction Continue
  }
}
