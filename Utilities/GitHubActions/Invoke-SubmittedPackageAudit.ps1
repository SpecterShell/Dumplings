#Requires -Version 7.6
# SPDX-License-Identifier: Apache-2.0
<#
.SYNOPSIS
  Audit packages submitted by recent Automation runs using the retained status history
  and the submitted task snapshots. Older Automation runs overwrote a single status.json;
  the current runner retains per-run snapshots so submissions that later leave the latest
  status can still be audited.
#>
[CmdletBinding()]
param (
  [Parameter(Mandatory)][ValidateNotNullOrWhiteSpace()][string]$StatusDirectory,
  [Parameter(Mandatory)][ValidateNotNullOrWhiteSpace()][string]$TasksPath,
  [Parameter(Mandatory)][ValidateNotNullOrWhiteSpace()][string]$OutputFile,
  [AllowNull()][string]$MarkdownFile,
  [AllowNull()][string]$StepSummaryPath,
  [ValidateRange(1, 1000)][int]$MaxHistoryRuns = 256,
  [ValidateRange(100, 20000)][int]$ReleaseNotesMaxLength = 10000
)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'SubmittedPackageAudit.psm1') -Force -ErrorAction Stop
$Payload = Invoke-SubmittedPackageAudit @PSBoundParameters
Write-Host ("Submitted package audit: runs={0} submitted={1} packagesWithFindings={2} findings={3}" -f $Payload.summary.runsScanned, $Payload.summary.submittedPackages, $Payload.summary.packagesWithFindings, $Payload.summary.findingCount)
