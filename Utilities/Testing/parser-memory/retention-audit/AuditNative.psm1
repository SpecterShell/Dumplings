# SPDX-License-Identifier: MIT

function Get-AuditMarker {
  <#
  .SYNOPSIS
    Allocate one test marker and optionally include it in a terminating error record.
  #>
  [CmdletBinding()]
  [OutputType([int])]
  param([string]$Path, [bool]$Fail, [switch]$Cancel)

  if (![IO.Path]::IsPathFullyQualified($Path)) { throw 'The audit expects a resolved filesystem path.' }
  if ($Cancel) { throw [OperationCanceledException]::new('Synthetic cancellation') }
  $marker = [Dumplings.RetentionAudit.Probe]::NewMarker($ExecutionContext, [runspace]::DefaultRunspace)
  if ($Fail) {
    $record = [Management.Automation.ErrorRecord]::new(
      [IO.InvalidDataException]::new('Synthetic decoder failure'), 'AuditDecoder', 'InvalidData', $marker)
    $PSCmdlet.ThrowTerminatingError($record)
  }
  1
}

Export-ModuleMember -Function Get-AuditMarker
