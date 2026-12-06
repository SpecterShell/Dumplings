#Requires -Version 7.4
<#
.SYNOPSIS
  Verify frozen proposals and run real-effect offline comparisons in grouped batches.
#>
param([Parameter(Mandatory)][string]$RunDirectory)
$ErrorActionPreference = 'Stop'
Import-Module "$PSScriptRoot/Policy.psm1" -Force
$inventory = Import-Csv (Join-Path $RunDirectory inventory.csv)
$results = foreach ($batch in $inventory | Where-Object Proposed -eq True | Group-Object Group) {
  $policies = @(foreach ($row in $batch.Group) {
      $before = Join-Path $RunDirectory "before/$($row.File)"
      $after = Join-Path $RunDirectory "after/$($row.File)"
      if ((Get-FileHash $before).Hash -cne $row.BeforeHash) { throw "Changed baseline: $($row.File)" }
      $p = Get-CustomGuardedPolicy ([IO.File]::ReadAllText($before))
      if (!$p.After -or $p.After.ReplaceLineEndings("`r`n") -cne [IO.File]::ReadAllText($after)) { throw "Unsupported proposal: $($row.File)" }
      # Extract the executable replay from the actual staged bytes, not just the planner's copy.
      $errors = $null
      $text = [IO.File]::ReadAllText($after)
      $ast = [Management.Automation.Language.Parser]::ParseInput($text, [ref]$null, [ref]$errors)
      if ($errors) { throw "Invalid staged PowerShell: $($row.File)" }
      $switch = $ast.EndBlock.Statements[-1]
      $start = $switch.Clauses[0].Item2.Extent.StartOffset + 1
      $end = $switch.Clauses[0].Item2.Statements[-2].Extent.StartOffset
      $offset = $ast.EndBlock.Statements[-2].Extent.StartOffset
      $actualReplay = $text.Substring($offset, $start - $offset) + "`r`n    Invoke-GuardedEnrichment `$this`r`n    " +
      $text.Substring($end, $switch.Extent.EndOffset - $end)
      if ($actualReplay -cne $p.AfterReplay) { throw "Replay does not represent staged bytes: $($row.File)" }
      @{ File = $row.File; Group = $p.Group; BeforeReplay = $p.BeforeReplay; AfterReplay = $p.AfterReplay
        MatchingGate = $(if ($p.Switch.Clauses[2].Item2.Extent.Text -match '"20\$') { 'year' } else { 'match' })
      }
    })
  $config = New-PesterConfiguration
  $config.Run.Container = New-PesterContainer -Path "$PSScriptRoot/Replay.Tests.ps1" -Data @{ Policies = @($policies) }
  $config.Run.PassThru = $true
  $config.Output.Verbosity = 'Detailed'
  $run = Invoke-Pester -Configuration $config
  foreach ($test in $run.Tests) {
    [pscustomobject]@{ File = $test.Data.File; Passed = $test.Result -eq 'Passed'; Cases = 46; Error = ($test.ErrorRecord -join "`n")
      BeforeHash = (Get-FileHash (Join-Path $RunDirectory "before/$($test.Data.File)")).Hash
      AfterHash  = (Get-FileHash (Join-Path $RunDirectory "after/$($test.Data.File)")).Hash
    }
  }
  if ($run.Tests.Count -ne $policies.Count -or $run.FailedContainersCount) { throw 'Incomplete replay.' }
}
$results | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $RunDirectory results.json) -Encoding utf8NoBOM
$results | Group-Object Passed | Select-Object Count, Name
