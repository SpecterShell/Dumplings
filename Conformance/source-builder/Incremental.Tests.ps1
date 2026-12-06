#Requires -Version 7.4
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Pester makes container parameters available in the test block.')]
param ([string]$BuilderPath)

Describe 'WinGet source builder incremental staging' -Tag Offline {
  It 'matches the golden scan, diff, and staged index without publishing' {
    if (!$BuilderPath) {
      Set-ItResult -Skipped -Because 'Pass a local builder executable with New-PesterContainer -Data @{ BuilderPath = ... }.'
      return
    }
    $builder = (Get-Item -LiteralPath $BuilderPath -ErrorAction Stop).FullName
    $sqlite = (Get-Command sqlite3 -CommandType Application -ErrorAction Stop).Source
    Import-Module powershell-yaml -ErrorAction Stop
    $gold = Get-Content -LiteralPath "$PSScriptRoot/incremental.v1.json" -Raw | ConvertFrom-Json -AsHashtable
    $snapshots = Get-Content -LiteralPath "$PSScriptRoot/normalized-snapshots.v1.json" -Raw | ConvertFrom-Json -AsHashtable
    $gold.contractVersion | Should -Be 1
    $repo = (New-Item -ItemType Directory "$TestDrive/repo").FullName
    $state = (New-Item -ItemType Directory "$TestDrive/state").FullName

    . (Join-Path $PSScriptRoot 'Support/SourceBuilderTest.ps1')
    function Invoke-LocalTool([string]$Executable, [string[]]$Arguments) {
      Invoke-SourceBuilderTestTool $Executable $Arguments $repo
    }

    $version = (Invoke-LocalTool $builder @('--version')).Trim()
    Write-Information "$version | SHA-256 $((Get-FileHash -LiteralPath $builder).Hash)" -InformationAction Continue
    $manifestRoot = Join-Path $repo 'manifests/e/Example/BuilderGate'
    $previousStage = $null
    $currentSnapshots = @{}
    foreach ($phase in $gold.phases) {
      $why = $phase.id
      if ($phase['write']) {
        $write = $phase['write']
        $directory = New-Item -ItemType Directory -Path (Join-Path $manifestRoot $write.version) -Force
        Copy-Item -LiteralPath (Join-Path "$PSScriptRoot/fixtures" $write.fixture) -Destination (Join-Path $directory.FullName 'Example.BuilderGate.yaml')
        $currentSnapshots[$write.version] = $snapshots[$write.fixture]
      } elseif ($phase['remove']) {
        Remove-Item -LiteralPath (Join-Path -Path $manifestRoot -ChildPath $phase['remove'] -AdditionalChildPath 'Example.BuilderGate.yaml') -ErrorAction Stop
        $currentSnapshots.Remove($phase['remove'])
      }

      $diff = Invoke-LocalTool $builder @('diff', '--repo-dir', $repo, '--state-dir', $state, '--json') | ConvertFrom-Json -AsHashtable
      foreach ($key in $phase.diff.Keys) { $diff[$key] | Should -Be $phase.diff[$key] -Because "$why / $key" }
      $null = Invoke-LocalTool $builder @('build', '--repo-dir', $repo, '--state-dir', $state, '--backend', 'rust', '--index-version', 'v2')

      $status = Invoke-LocalTool $builder @('status', '--state-dir', $state, '--json') | ConvertFrom-Json -AsHashtable
      $status.last_staged_backend | Should -BeExactly 'rust' -Because $why
      $status.last_staged_index_version | Should -BeExactly 'v2' -Because $why
      $status.current_counts.versions | Should -Be $phase.versions.Count -Because $why
      $status.current_counts.packages | Should -Be 1 -Because $why
      $status.current_counts.published_files | Should -Be 0 -Because $why
      $status.Contains('last_published_build_id') | Should -BeTrue -Because $why
      $status.last_published_build_id | Should -BeNullOrEmpty -Because $why

      $queue = Get-Content -LiteralPath (Join-Path $state 'validation-queue.json') -Raw | ConvertFrom-Json -AsHashtable -NoEnumerate
      $queue.Count | Should -Be $phase.queued.Count -Because $why
      ($queue.package_version -join '|') | Should -BeExactly ($phase.queued -join '|') -Because $why
      foreach ($requirement in $queue) {
        $requirement.package_id | Should -BeExactly $gold.packageIdentifier -Because $why
        $requirement.reason | Should -BeExactly ($phase.queueReason ?? 'added') -Because $why
        $requirement.installer.installer_sha256 |
          Should -BeExactly ($phase.installerIdentitySha256Override ?? $gold.installerIdentitySha256[$requirement.package_version]) -Because $why
      }

      $record = Invoke-LocalTool $builder @('show', 'package', '--state-dir', $state, $gold.packageIdentifier, '--json') | ConvertFrom-Json -AsHashtable
      ($record.versions.package_version | Sort-Object) -join '|' | Should -BeExactly (($phase.versions.Keys | Sort-Object) -join '|') -Because $why
      foreach ($stored in $record.versions) {
        $expected = $currentSnapshots[$stored.package_version]
        $stored.version_dir | Should -BeExactly $expected.versionDirectory -Because $why
        $stored.package_id | Should -BeExactly $expected.packageIdentifier -Because $why
        $stored.package_version | Should -BeExactly $expected.packageVersion -Because $why
        $stored.channel | Should -BeExactly $expected.channel -Because $why
        $stored.published_manifest_relpath | Should -BeExactly $expected.publishedManifestRelativePath -Because $why
        [Convert]::ToHexString([byte[]]$stored.version_content_sha256).ToLowerInvariant() | Should -BeExactly $expected.contentSha256 -Because $why
        [Convert]::ToHexString([byte[]]$stored.published_manifest_sha256).ToLowerInvariant() |
          Should -BeExactly $expected.publishedManifestSha256 -Because $why
        $storedInstallers = ConvertFrom-Json -InputObject $stored.installers_json -AsHashtable -NoEnumerate
        ($storedInstallers.installer_sha256 -join '|') | Should -BeExactly ($expected.installerIdentitySha256 -join '|') -Because $why
      }

      $verified = Invoke-LocalTool $builder @('verify', 'staged', '--state-dir', $state, '--json') | ConvertFrom-Json -AsHashtable
      $verified.build_id | Should -Be $status.last_staged_build_id -Because $why
      $verified.stage_root_exists | Should -BeTrue -Because $why
      $verified.publish_db_exists | Should -BeTrue -Because $why
      $verified.tracked_manifest_count | Should -Be $phase.versions.Count -Because $why
      $verified.tracked_package_count | Should -Be 1 -Because $why
      $verified.missing_manifests | Should -BeNullOrEmpty -Because $why
      $verified.missing_package_files | Should -BeNullOrEmpty -Because $why

      $stage = Join-Path -Path $state -ChildPath 'staging' -AdditionalChildPath "build-$($verified.build_id)"
      $index = Join-Path $stage 'index-publish.db'
      (Invoke-LocalTool $sqlite @('-batch', '-readonly', $index, 'PRAGMA integrity_check;')).Trim() | Should -BeExactly 'ok' -Because $why
      $rows = @(Invoke-LocalTool $sqlite @('-batch', '-readonly', '-json', $index, 'SELECT id, name, latest_version, lower(hex(hash)) AS sidecar_sha256 FROM packages;') |
          ConvertFrom-Json)
      $rows.Count | Should -Be 1 -Because $why
      $rows[0].id | Should -BeExactly $gold.packageIdentifier -Because $why
      $rows[0].latest_version | Should -BeExactly $phase.latest -Because $why
      $rows[0].name | Should -BeExactly $phase.versions[$phase.latest] -Because $why
      $sidecars = @(Get-ChildItem -LiteralPath (Join-Path $stage 'packages') -Filter 'versionData.mszyml' -File -Recurse)
      $sidecars.Count | Should -Be 1 -Because $why
      (Get-FileHash -LiteralPath $sidecars[0].FullName).Hash.ToLowerInvariant() | Should -BeExactly $rows[0].sidecar_sha256 -Because $why

      $manifests = @(Get-ChildItem -LiteralPath (Join-Path $stage 'manifests') -Filter '*.yaml' -File -Recurse | ForEach-Object {
          Get-Content -LiteralPath $_.FullName -Raw | ConvertFrom-Yaml -Ordered
        })
      ($manifests.PackageVersion | Sort-Object) -join '|' | Should -BeExactly (($phase.versions.Keys | Sort-Object) -join '|') -Because $why
      foreach ($manifest in $manifests) {
        $manifest.PackageIdentifier | Should -BeExactly $gold.packageIdentifier -Because $why
        $manifest.PackageName | Should -BeExactly $phase.versions[$manifest.PackageVersion] -Because $why
        $manifest.Installers.Count | Should -Be 1 -Because $why
        $manifest.Installers[0].InstallerSha256 |
          Should -BeExactly ($phase.artifactSha256Override ?? $gold.artifactSha256[$manifest.PackageVersion]) -Because $why
      }
      if ($phase.reusesStage) {
        (Get-StagedFileFingerprint $stage) -join "`n" | Should -BeExactly ((Get-StagedFileFingerprint $previousStage) -join "`n") -Because $why
      }
      $previousStage = $stage
      Write-Information "$why : build $($verified.build_id), latest $($rows[0].latest_version), versions $($manifests.Count), queued $($queue.Count)" -InformationAction Continue
    }
  }
}
