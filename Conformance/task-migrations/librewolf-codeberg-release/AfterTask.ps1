# SPDX-License-Identifier: MIT

param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

if (!$Context.Task.InvocationSucceeded) { return }
$requests = if ($Global:DryRunFixture.provider) {
  $Context.Storage['CodebergReleaseFixtureHandler'].Requests
} else { $Global:LibreWolfLegacyFeedRequests }
if ($requests -ne 1) { throw "Expected exactly one feed request; received $requests." }
$decision = $Context.Task.PendingTaskUpdate
$hasUpdate = $decision.Outcome -ceq 'Updated'
$needsMetadata = $decision.Outcome -cin 'Updated', 'Changed'
if (!$decision.Completed -or $decision.ShouldWrite -ne $needsMetadata -or
  $decision.ShouldMessage -ne $needsMetadata -or $decision.ShouldSubmit -ne $hasUpdate) {
  throw 'The task did not consume its update decision with the expected effects.'
}
& (Join-Path $PSScriptRoot 'CaptureAfterTask.ps1') -Context $Context
