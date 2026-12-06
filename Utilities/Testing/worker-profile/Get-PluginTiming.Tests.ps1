#Requires -Version 7.4
# SPDX-License-Identifier: MIT

Describe 'Per-worker import ranking' {
  BeforeAll { $reader = Join-Path $PSScriptRoot 'Get-PluginTiming.ps1' }

  It 'separates layouts and attributes the part outside plugin timers to the loader' {
    $samples = foreach ($time in 10, 30, 50) {
      @{ Scenario = "fresh-$time"; Imports = @(@{ PluginImportMs = $time + 8; Plugins = @(@{ Plugin = 'Test'; Milliseconds = $time }) }) }
    }
    $samples += @{
      Scenario = 'within-run-two-workers'; Imports = @(
        @{ PluginImportMs = 120; Plugins = @(@{ Plugin = 'Test'; Milliseconds = 100 }) }
        @{ PluginImportMs = 210; Plugins = @(@{ Plugin = 'Test'; Milliseconds = 200 }) }
      )
    }
    ConvertTo-Json -InputObject $samples -Depth 6 | Set-Content -LiteralPath (Join-Path $TestDrive 'measurements.json')
    $fresh = & $reader -Run $TestDrive
    $fresh[0].Plugin | Should -BeExactly 'Test'
    $fresh[0].Workers | Should -Be 3
    $fresh[0].MedianMs | Should -Be 30
    $fresh[1].MedianMs | Should -Be 8
    $parallel = & $reader -Run $TestDrive -Layout Parallel
    $parallel[0].MedianMs | Should -Be 150
    $parallel[1].MedianMs | Should -Be 15
    { & $reader -Run $TestDrive -Layout Serial } | Should -Throw '*No Serial worker*'
  }
}
