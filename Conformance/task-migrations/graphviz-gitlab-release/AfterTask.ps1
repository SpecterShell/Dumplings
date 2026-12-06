# SPDX-License-Identifier: MIT

param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

if (!$Context.Task.InvocationSucceeded) { return }
$requests = if ($Global:DryRunFixture.provider) {
  $Context.Storage['GitLabReleaseFixtureHandler'].Requests
} else { $Global:GraphvizLegacyFeedRequests }
if ($requests -ne 1) { throw "Expected exactly one feed request; received $requests." }
$decision = $Context.Task.PendingTaskUpdate
$hasUpdate = $decision.Outcome -ceq 'Updated'
if (!$decision.Completed -or $decision.ShouldWrite -ne $hasUpdate -or
  $decision.ShouldMessage -ne $hasUpdate -or $decision.ShouldSubmit -ne $hasUpdate) {
  throw 'The task did not consume its update decision with the expected effects.'
}
& (Join-Path $PSScriptRoot 'CaptureAfterTask.ps1') -Context $Context
