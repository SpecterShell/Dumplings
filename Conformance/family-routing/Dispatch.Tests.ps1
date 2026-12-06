#Requires -Version 7.4
param([scriptblock]$Dispatch)

BeforeDiscovery {
  $pack = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'dispatch.v1.json') -Raw | ConvertFrom-Json -AsHashtable
  if ($pack.contractVersion -ne 1) { throw 'Unsupported family routing fixture version.' }
  $script:dispatchCases = foreach ($case in $pack.cases) {
    foreach ($order in $case.loadOrders) {
      $registrations = [ordered]@{}
      foreach ($id in $order) { $registrations.Add($id, $pack.registrations[$id]) }
      @{
        Id               = $case.id
        Order            = $order -join ', '
        RegistrationJson = ConvertTo-Json $registrations -Depth 12 -Compress
        RequestJson      = ConvertTo-Json $case.request -Compress
        Expected         = $case.expected
      }
    }
  }
}

Describe 'Installer family dispatch adapter' {
  BeforeAll {
    if (!$Dispatch) {
      $infrastructure = Join-Path $PSScriptRoot '../../Modules/Dumplings.Plugins/Plugins/Installer.Toolkit/Libraries/Infrastructure'
      Import-Module (Join-Path $infrastructure 'FileSystem.psm1'), (Join-Path $infrastructure 'InstallerFamilyRegistry.psm1') -ErrorAction Stop
      $Dispatch = { param($Registrations, $Request) & (Join-Path $PSScriptRoot 'Replay-Dispatch.ps1') $Registrations $Request $TestDrive }
    }
  }
  It '<Id> with registration order [<Order>]' -ForEach $script:dispatchCases {
    # The adapter owns one fresh registry/session per invocation. Only the test sees Expected.
    $actual = $Dispatch.InvokeReturnAsIs((ConvertFrom-Json $RegistrationJson -AsHashtable), (ConvertFrom-Json $RequestJson -AsHashtable))
    ($actual -is [Collections.IDictionary]) | Should -BeTrue -Because 'the adapter returns one observation dictionary'
    foreach ($key in $Expected.Keys) {
      $actual.Contains($key) | Should -BeTrue -Because "the observation '$key' must exist, even when null"
      $value = $actual[$key]
      $want = $Expected[$key]
      if ($key -ceq 'candidateSet') {
        ($value -is [array]) | Should -BeTrue -Because 'a candidate set is a JSON array'
        $value = @($value | Sort-Object -CaseSensitive -Culture en-US)
        $want = @($want | Sort-Object -CaseSensitive -Culture en-US)
      }
      (ConvertTo-Json -InputObject $value -Compress) | Should -BeExactly (ConvertTo-Json -InputObject $want -Compress) -Because $key
    }
  }
}
