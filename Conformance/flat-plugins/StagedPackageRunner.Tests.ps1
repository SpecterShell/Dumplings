#Requires -Version 7.6
# SPDX-License-Identifier: MIT

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares BeforeAll values with It blocks.')]
param([string]$BaselineStage)

Describe 'Functional task runner parity' -Tag Offline -Skip:(-not $IsWindows) {
  BeforeAll {
    $repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
    $runner = Join-Path $repo 'Core/Index.ps1'
    $build = Join-Path $repo 'Utilities/Testing/New-DumplingsPluginStage.ps1'
    $fixture = Join-Path $repo 'Conformance/task-migrations/functional'
    $missing = @('powershell-yaml', 'PowerHTML', 'Microsoft.PowerShell.ThreadJob' | Where-Object { -not (Get-Module -Name $_ -ListAvailable) })
    if (!$missing.Count) {
      $built = & $build -Destination (Join-Path $TestDrive 'package build') -Plugin Task.Package, Task.Simple, Host.StatusReport
      $stage = Join-Path $TestDrive 'relocated package stage'
      [IO.Directory]::Move($built.FullName, $stage)
    }
    $runs = @{}

    function Initialize-RunnerFixture ([string]$Root, [string]$Mode) {
      $package = (New-Item -ItemType Directory -Path "$Root/Tasks/Offline.Package" -Force).FullName
      $simple = (New-Item -ItemType Directory -Path "$Root/Tasks/Offline.Simple").FullName
      Set-Content -LiteralPath "$Root/Preference.yaml" -Value @'
Force: false
Dry: true
EnableWrite: false
EnableMessage: false
EnableSubmit: false
Timeout: 90
'@
      Set-Content -LiteralPath "$package/Config.yaml" -Value @'
Type: PackageTask
WinGetIdentifier: Offline.Package
CheckVersionOnly: false
Notes: Offline runner fixture
'@
      Set-Content -LiteralPath "$simple/Config.yaml" -Value 'Type: SimpleTask'
      Set-Content -LiteralPath "$package/Log_1.yaml" -Value @'
StateFormat: 2
SnapshotId: 1
State:
  Version: '1.2.3'
  Installer:
  - Architecture: x64
    InstallerUrl: https://example.invalid/previous-x64.exe
  - Architecture: arm64
    InstallerUrl: https://example.invalid/previous-arm64.exe
  Locale: []
'@
      Set-Content -LiteralPath "$package/State.yaml" -Value @'
SnapshotId: 1
Comparison:
  Version: '1.2.3'
'@
      Copy-Item -LiteralPath "$fixture/Package.ps1" -Destination "$package/Script.ps1"
      Copy-Item -LiteralPath "$fixture/Simple.ps1" -Destination "$simple/Script.ps1"
      [IO.File]::WriteAllText("$package/owned [fixture].exe", '2.0.0:owned')
      [IO.File]::WriteAllText("$package/borrowed [fixture].exe", '2.0.0:borrowed')
      if ($Mode -ne 'checkout') {
        $unexpected = (New-Item -ItemType Directory -Path "$Root/Modules/UnexpectedLegacy/Hooks" -Force).FullName
        Set-Content -LiteralPath "$Root/Modules/UnexpectedLegacy/Index.ps1" -Value "throw 'The staged run loaded a legacy module.'"
        Set-Content -LiteralPath "$unexpected/RunnerStarting.ps1" -Value "throw 'The staged run invoked a legacy hook.'"
      }
    }

    function Invoke-RunnerFixture ([string]$Mode, [int]$Workers) {
      $root = Join-Path $TestDrive "$Mode project $Workers"
      Initialize-RunnerFixture -Root $root -Mode $Mode
      $statePath = Join-Path $root 'Tasks/Offline.Package/State.yaml'
      $initialHash = (Get-FileHash -LiteralPath $statePath).Hash
      $runnerLog = Join-Path $root 'runner.log'
      $selection = switch ($Mode) {
        'checkout' { Join-Path $repo 'Modules/Dumplings.Plugins' }
        'baseline' { $BaselineStage }
        default { $stage }
      }
      $preset = & "$repo/Utilities/Testing/New-DumplingsTestPreset.ps1" -Path "$root/Runner.yaml" -Store @{ plugins = $selection } -Plugin Task.Package, Task.Simple, Host.StatusReport
      Push-Location -LiteralPath $root
      try {
        & (Join-Path $PSHOME 'pwsh.exe') -NoProfile -NonInteractive -File "$fixture/Invoke-RunnerProof.ps1" -Runner $runner -Root $root -Workers $Workers -Preset $preset *> $runnerLog
        $exitCode = $LASTEXITCODE
      } finally { Pop-Location }
      if ($exitCode) { throw "$Mode/$Workers runner failed:`n$(Get-Content -LiteralPath $runnerLog -Raw)" }

      (Get-FileHash -LiteralPath $statePath).Hash | Should -BeExactly $initialHash
      @(Get-ChildItem -LiteralPath "$root/Tasks/Offline.Package" -Filter 'Log_*.yaml') | Should -HaveCount 1
      Test-Path -LiteralPath "$root/Outputs/WinGet" | Should -BeFalse
      Get-Content -LiteralPath $runnerLog -Raw | Should -Match 'Simple task received its context'
      @{
        Tasks  = Get-Content -LiteralPath "$root/result.json" -Raw | ConvertFrom-Json -AsHashtable
        Report = Get-Content -LiteralPath "$root/Outputs/Status/status.json" -Raw | ConvertFrom-Json -AsHashtable
      }
    }

    function Get-RunnerFixtureResult ([string]$Mode, [int]$Workers) {
      $key = "$Mode/$Workers"
      if (!$runs.ContainsKey($key)) { $runs[$key] = Invoke-RunnerFixture -Mode $Mode -Workers $Workers }
      $runs[$key]
    }
  }

  It 'returns detached results and cleans up owned resources in <Mode> with <Workers> worker(s)' -ForEach @(
    @{ Mode = 'checkout'; Workers = 1 }
    @{ Mode = 'checkout'; Workers = 2 }
    @{ Mode = 'staged'; Workers = 1 }
    @{ Mode = 'staged'; Workers = 2 }
  ) {
    if ($missing.Count) {
      Set-ItResult -Skipped -Because "Offline runner prerequisites are missing: $($missing -join ', ')."
      return
    }
    $run = Get-RunnerFixtureResult -Mode $Mode -Workers $Workers
    $report = $run.Report
    $report.stopReason | Should -BeExactly 'Completed'
    $report.summary.total | Should -Be 2
    $report.summary.succeeded | Should -Be 2
    foreach ($entry in $report.tasks) { $entry.state | Should -BeExactly 'Succeeded' }
    $packageStatus = $report.tasks | Where-Object name -CEQ 'Offline.Package'
    $packageStatus.identifier | Should -BeExactly 'Offline.Package'
    $packageStatus.version | Should -BeExactly '2.0.0'
    $packageStatus.statuses | Should -Be @('Updated', 'Changed')

    $package = $run.Tasks['Offline.Package']
    $package.Type | Should -BeExactly 'PackageTask'
    $package.LastState.Version | Should -BeExactly '1.2.3'
    $package.CurrentState.Version | Should -BeExactly '2.0.0'
    $package.Status | Should -Be @('Updated', 'Changed')
    $package.CurrentState.Installer.InstallerUrl | Should -Be @('https://example.invalid/owned.exe', 'https://example.invalid/borrowed.exe')
    $expectedHashes = foreach ($body in '2.0.0:owned', '2.0.0:borrowed') {
      [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($body)))
    }
    $package.CurrentState.Installer.InstallerSha256 | Should -Be $expectedHashes
    $package.CurrentState.Locale[0].Value | Should -BeExactly 'Offline notes'
    $package.Logs | Should -Contain 'Offline runner fixture'
    ($package.Logs -join "`n") | Should -Match '(?m)^Updated: 1\.2\.3 .* 2\.0\.0$'
    $run.Tasks['Offline.Simple'].Type | Should -BeExactly 'SimpleTask'
    if ($Mode -ne 'checkout' -or $Workers -ne 1) {
      $references = @(@{ Mode = 'checkout'; Workers = 1 })
      if ($Mode -eq 'staged' -and $BaselineStage) { $references += @{ Mode = 'baseline'; Workers = $Workers } }
      foreach ($reference in $references) {
        $baseline = Get-RunnerFixtureResult @reference
        $expected = "$($reference.Mode)/$($reference.Workers)"
        foreach ($field in 'summary', 'tasks') {
          $actualVal = $run.Report[$field]
          $baseVal = $baseline.Report[$field]
          if ($field -eq 'tasks') {
            $actualVal = @($actualVal | ForEach-Object { $c = [ordered]@{}; foreach ($k in $_.Keys) { if ($k -ne 'worker' -and $k -ne 'durationSeconds') { $c[$k] = $_[$k] } }; $c })
            $baseVal = @($baseVal | ForEach-Object { $c = [ordered]@{}; foreach ($k in $_.Keys) { if ($k -ne 'worker' -and $k -ne 'durationSeconds') { $c[$k] = $_[$k] } }; $c })
          }
          (ConvertTo-Json -InputObject $actualVal -Depth 30 -Compress) |
            Should -BeExactly (ConvertTo-Json -InputObject $baseVal -Depth 30 -Compress) -Because "$Mode/$Workers report $field must match $expected"
        }
        [Text.Json.Nodes.JsonNode]::DeepEquals(
          [Text.Json.Nodes.JsonNode]::Parse((ConvertTo-Json -InputObject $run.Tasks -Depth 30 -Compress)),
          [Text.Json.Nodes.JsonNode]::Parse((ConvertTo-Json -InputObject $baseline.Tasks -Depth 30 -Compress))
        ) | Should -BeTrue -Because "$Mode/$Workers detached task results must match $expected"
      }
    }
  }

  It 'runs real Task.Package Cordis lifecycle hooks in Process isolation with package-only selection, Ice retry, signature observation, and Skip handling' {
    if ($missing.Count) {
      Set-ItResult -Skipped -Because "Offline runner prerequisites are missing: $($missing -join ', ')."
      return
    }
    $root = Join-Path $TestDrive 'process-package-only'
    Initialize-RunnerFixture -Root $root -Mode 'staged'
    # Enable StateFormat: 2 + Ice + cached installer file on a dedicated package task so BOTH task:before (Ice) and task:after (signature observation) are directly observable.
    $iceDir = (New-Item -ItemType Directory -Path "$root/Tasks/Offline.Ice" -Force).FullName
    $iceMarker = Join-Path $iceDir 'ice-before-hook-ran.txt'
    $dummyExe = Join-Path $iceDir 'after-hook.exe'
    [IO.File]::WriteAllText($dummyExe, 'synthetic-unsigned-exe')
    Set-Content -LiteralPath "$iceDir/Config.yaml" -Value @"
Type: PackageTask
WinGetIdentifier: Offline.Ice
StateFormat: 2
Skip: false
Ice:
  Fields:
  - ReleaseNotes
  RetryRuns: 2
"@
    Set-Content -LiteralPath "$iceDir/Data.yaml" -Value @"
PendingMetadata:
- SnapshotId: 1
  Target:
    PackageIdentifier: Offline.Ice
    PackageVersion: 1.0.0
    SourceVersion: 1.0.0
    PackageLocale: en-US
    PublicationBindings:
    - TargetId: offline-pub
  Lookup: {}
  PendingFields:
  - ReleaseNotes
  RemainingRuns: 2
  Values: {}
  LastRunId: previous
"@
    Set-Content -LiteralPath "$iceDir/Ice.ps1" -Value @"
param(`$Target, `$Lookup, `$Fields, `$Response)
Set-Content -LiteralPath '$($iceMarker.Replace("'", "''"))' -Value "ran:`$(`$Target.PackageVersion)"
@{ ReleaseNotes = 'Recovered in task:before' }
"@
    Set-Content -LiteralPath "$iceDir/Script.ps1" -Value @"
param(`$Context)
`$Context.CurrentState.Version = '1.0.0'
`$Context.CurrentState.Installer = @([ordered]@{ Architecture = 'x64'; InstallerUrl = 'https://example.invalid/after-hook.exe' })
`$Context.InstallerFiles['https://example.invalid/after-hook.exe'] = '$($dummyExe.Replace("'", "''"))'
"@

    $skippedDir = (New-Item -ItemType Directory -Path "$root/Tasks/Offline.Skipped" -Force).FullName
    $skippedIceMarker = Join-Path $skippedDir 'ice-skipped-marker.txt'
    Set-Content -LiteralPath "$skippedDir/Config.yaml" -Value @"
Type: PackageTask
WinGetIdentifier: Offline.Skipped
StateFormat: 2
Skip: true
Ice:
  Fields:
  - ReleaseNotes
  RetryRuns: 2
"@
    Set-Content -LiteralPath "$skippedDir/Data.yaml" -Value @"
PendingMetadata:
- SnapshotId: 1
  Target:
    PackageIdentifier: Offline.Skipped
    PackageVersion: 1.0.0
    SourceVersion: 1.0.0
    PackageLocale: en-US
    PublicationBindings:
    - TargetId: offline-pub
  Lookup: {}
  PendingFields:
  - ReleaseNotes
  RemainingRuns: 2
  Values: {}
  LastRunId: previous
"@
    Set-Content -LiteralPath "$skippedDir/Ice.ps1" -Value @"
param(`$Target, `$Lookup, `$Fields, `$Response)
Set-Content -LiteralPath '$($skippedIceMarker.Replace("'", "''"))' -Value 'should-not-run'
@{ ReleaseNotes = 'Should never be fetched for skipped task' }
"@
    Set-Content -LiteralPath "$skippedDir/Script.ps1" -Value "param(`$Context)`nthrow 'Skipped Task.Package task must not execute its script.'"
    $preset = & "$repo/Utilities/Testing/New-DumplingsTestPreset.ps1" -Path "$root/Runner.yaml" -Store @{ plugins = $stage } -Plugin Task.Package, Host.StatusReport
    $runnerLog = Join-Path $root 'runner.log'
    $outJson = Join-Path $root 'proc-result.json'
    Push-Location -LiteralPath $root
    try {
      & (Join-Path $PSHOME 'pwsh.exe') -NoProfile -NonInteractive -Command {
        param($Runner, $Preset, $OutPath)
        $ErrorActionPreference = 'Stop'
        $res = @(& $Runner -PresetPath $Preset -Name 'Offline.Package', 'Offline.Ice', 'Offline.Skipped' -ThrottleLimit 2 -WorkerIsolation Process -PassThru)
        $res | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $OutPath
      } -args $runner, $preset, $outJson *> $runnerLog
      $exitCode = $LASTEXITCODE
    } finally { Pop-Location }
    $exitCode | Should -Be 0 -Because (Get-Content -LiteralPath $runnerLog -Raw)
    $report = Get-Content -LiteralPath "$root/Outputs/Status/status.json" -Raw | ConvertFrom-Json
    $report.stopReason | Should -BeExactly 'Completed'
    $report.summary.total | Should -Be 3
    $report.summary.succeeded | Should -Be 2
    $report.summary.skipped | Should -Be 1
    $results = @(Get-Content -LiteralPath $outJson -Raw | ConvertFrom-Json)
    $pkg = $results | Where-Object Name -CEQ 'Offline.Package'
    $pkg.InvocationSucceeded | Should -BeTrue
    $pkg.CurrentState.Version | Should -BeExactly '2.0.0'
    $pkg.Status | Should -Be @('Updated', 'Changed')
    # Direct proof that Task.Package/Runtime.ps1 task:before ran Invoke-DumplingsTaskIce
    Test-Path -LiteralPath $iceMarker -PathType Leaf | Should -BeTrue
    (Get-Content -LiteralPath $iceMarker -Raw).Trim() | Should -BeExactly 'ran:1.0.0'
    # Direct proof that Task.Package/Runtime.ps1 task:after ran Register-PackageTaskCachedInstallerSignature
    $ice = $results | Where-Object Name -CEQ 'Offline.Ice'
    $ice.InvocationSucceeded | Should -BeTrue
    ($ice.Logs -join "`n") | Should -Match 'Installer signature'
    $skipped = $results | Where-Object Name -CEQ 'Offline.Skipped'
    $skipped.InvocationSkipped | Should -BeTrue
    # Direct proof that Task.Package/Runtime.ps1 task:before honored Skip: true and did not run Ice.ps1
    Test-Path -LiteralPath $skippedIceMarker -PathType Leaf | Should -BeFalse
  }
}
