# SPDX-License-Identifier: MIT

param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

if (!$Context.Task.InvocationSucceeded) { return }
$requests = if ($Global:DryRunFixture.provider) {
  $Context.Storage['AtomGitReleaseFixtureHandler'].Requests
} else { $Global:AtomCodeLegacyFeedRequests }
if ($requests -ne 1) { throw "Expected exactly one AtomGit request; received $requests." }
$decision = $Context.Task.PendingTaskUpdate
$hasChange = $decision.Outcome -cin 'Updated', 'Changed'
if (!$decision.Completed -or $decision.ShouldWrite -ne $hasChange -or
  $decision.ShouldMessage -ne $hasChange -or $decision.ShouldSubmit -ne ($decision.Outcome -ceq 'Updated')) {
  throw 'The task did not consume its update decision with the expected effects.'
}
& (Join-Path $PSScriptRoot 'CaptureAfterTask.ps1') -Context $Context
