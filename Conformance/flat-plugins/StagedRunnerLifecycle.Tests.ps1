#Requires -Version 7.6
# SPDX-License-Identifier: MIT

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares BeforeAll variables with It blocks.')]
param()

Describe 'Staged runner browser failure and cleanup' -Tag Offline -Skip:(-not $IsWindows) {
  BeforeAll {
    $repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
    $runner = Join-Path $repo 'Core/Index.ps1'
    $build = Join-Path $repo 'Utilities/Testing/New-DumplingsPluginStage.ps1'
  }

  It 'reports a failed browser task and releases both pools in the <Selection> stage with <Workers> worker(s)' -ForEach @(
    @{ Selection = 'focused'; Workers = 1 }
    @{ Selection = 'full'; Workers = 1 }
    @{ Selection = 'full'; Workers = 2 }
  ) {
    $plugins = if ($Selection -eq 'full') {
      Import-Module "$repo/Core/Libraries/PluginLayout.psm1"
      (Read-DumplingsPluginStore -Path "$repo/Modules/Dumplings.Plugins").Order
    } else { 'Browser.Playwright', 'Browser.WebDriver', 'Host.StatusReport', 'Messaging.Core', 'Task.Simple' }
    $project = Join-Path $TestDrive "$Selection-$Workers"
    $task = [IO.Directory]::CreateDirectory((Join-Path $project 'Tasks/Offline.Browser')).FullName
    $dependent = [IO.Directory]::CreateDirectory((Join-Path $project 'Tasks/Offline.Blocked')).FullName
    $stage = (& $build -Plugin $plugins -Destination (Join-Path $project 'stage')).FullName
    $preset = & (Join-Path $repo 'Utilities/Testing/New-DumplingsTestPreset.ps1') -Path "$project/Runner.yaml" -Store @{ stage = $stage } -Plugin $plugins

    Set-Content -LiteralPath "$project/Preference.yaml" -Value @'
Dry: true
EnableWrite: false
EnableMessage: false
EnableSubmit: false
Timeout: 90
'@
    Set-Content -LiteralPath "$dependent/Config.yaml" -Value @'
Type: SimpleTask
DependsOn:
- Offline.Browser
'@
    Set-Content -LiteralPath "$dependent/Script.ps1" -Value 'param($Context) throw "A failed browser task unlocked its dependent."'
    Set-Content -LiteralPath "$task/Config.yaml" -Value 'Type: SimpleTask'
    Set-Content -LiteralPath "$task/Script.ps1" -Value @'
param($Context)
$duration = [timespan]::FromSeconds(30)
$factory = { [Dumplings.WebDriver.WebDriverResource]::new('offline', $null, 0, 'offline', @()) }
$Global:DumplingsStorage.BrowserProof = @{}
foreach ($browser in 'WebDriver', 'Playwright') {
  $owner = Get-Variable -Name "Dumplings${browser}LeaseOwnerId" -Scope Global -ValueOnly
  if ($owner -notlike "DumplingsWok*/$($Context.Name)/*") { throw "Wrong $browser lease owner: $owner" }
  $pool = $Global:DumplingsStorage["__Dumplings${browser}LeasePool"] = [Dumplings.WebDriver.WebDriverLeasePool]::new()
  $lease = $pool.Acquire($owner, 'offline', $factory, $duration, $duration)
  if (!$pool.Release($owner, $lease.Generation, 'Failed', $true, "offline $browser failure")) { throw "Failed to record the lease outcome." }
  $Global:DumplingsStorage.BrowserProof[$browser] = @{ Pool = $pool; Owner = $owner }
}
'@

    $output = & (Join-Path $PSHOME 'pwsh.exe') -NoProfile -NonInteractive -WorkingDirectory $project -Command {
      param($Runner, $Preset, $Workers)
      $ErrorActionPreference = 'Stop'
      $tasks = @(& $Runner -PresetPath $Preset -ThrottleLimit ([int]$Workers) -PassThru)
      if ($tasks.Count -ne 1 -or $tasks[0].Name -cne 'Offline.Browser' -or $tasks[0].InvocationSucceeded -or $tasks[0].InvocationSkipped) {
        throw 'The runner did not return the failed browser task and suppress its dependent.'
      }
      if ($Global:DumplingsStorage.BrowserProof.Count -ne 2) { throw 'The task did not register both lease outcomes.' }
      foreach ($browser in 'WebDriver', 'Playwright') {
        $probe = $Global:DumplingsStorage.BrowserProof[$browser]
        if ($probe.Pool.GetOutcome($probe.Owner)) { throw "$browser AfterTask did not consume its lease outcome." }
        if ($Global:DumplingsStorage.ContainsKey("__Dumplings${browser}LeasePool")) { throw "$browser RunnerStopping left its pool in storage." }
        $duration = [timespan]::FromSeconds(1)
        try {
          $null = $probe.Pool.Acquire('late caller', 'offline', { throw 'A disposed pool invoked its factory.' }, $duration, $duration)
          throw "$browser RunnerStopping did not dispose its pool."
        } catch [ObjectDisposedException] {}
      }
      if ($Global:DumplingsStorage.ContainsKey('__DumplingsMessageQueueRuntime')) { throw 'RunnerStopping left the message queue running.' }
      if (Get-Variable -Name DumplingsWebDriverLeaseOwnerId, DumplingsPlaywrightLeaseOwnerId -Scope Global -ErrorAction Ignore) { throw 'Browser ownership leaked into the coordinator.' }
      if (Get-Job -Name 'DumplingsWok*' -ErrorAction Ignore) { throw 'Worker jobs leaked into the coordinator.' }
      'Lifecycle verified'
    } -args $runner, $preset, $Workers 2>&1
    $LASTEXITCODE | Should -Be 0 -Because ($output -join "`n")
    $output | Should -Contain 'Lifecycle verified'
    $diagnostic = $output -match 'task cleanup hook failed'
    $diagnostic | Should -Match 'offline WebDriver failure'
    $diagnostic | Should -Match 'offline Playwright failure'
    $report = Get-Content -LiteralPath "$project/Outputs/Status/status.json" -Raw | ConvertFrom-Json
    $report.stopReason | Should -BeExactly 'Completed'
    $failed = $report.tasks | Where-Object name -CEQ 'Offline.Browser'
    $failed.state | Should -BeExactly 'Failed'
    $failed.error | Should -Match 'offline WebDriver failure'
    $failed.error | Should -Match 'offline Playwright failure'
    ($report.tasks | Where-Object name -CEQ 'Offline.Blocked').state | Should -BeExactly 'Blocked'
  }
}
