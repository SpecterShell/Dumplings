# Custom history switches

This cohort contains exactly 70 five-clause release-history switches with `$OldReleases.Contains` predicates. `inventory.json` lists owned paths without embedding vendor code. `policies.json` defines two representatives using the synthetic `Policy.ps1` template: 66 tasks enrich history on rollback, while four Softland tasks skip rollback enrichment and notify on unknown rollback history. Full original and proposed sources live only in ignored `Sandbox/Evidence/custom-history/proposals.json`. Full replay also requires the frozen before tree. Prepare refuses a different cohort or an already changed task. Do not regenerate the baseline after applying a migration.

The transformation replaces comparison with `Get-DumplingsTaskUpdate -RecordCheck`, retains the ordered regex cascade, and uses explicit state writes and `Send-DumplingsTaskMessage -FollowLog`. It does not use standard completion. The metadata clause and all code outside the switch remain unchanged.

```powershell
./Conformance/task-migrations/custom-history/Prepare.ps1
./Conformance/task-migrations/custom-history/Apply.ps1 -Batch 1 -BeforePath Sandbox/Evidence/custom-branch-review/before
# Repeat Apply for batches 2 through 7.
./Conformance/task-migrations/custom-history/Report.ps1
# Standalone policy replay does not need ignored evidence.
Invoke-Pester ./Conformance/task-migrations/custom-history/Replay.Tests.ps1
# Read-only full replay, without applying a batch.
$container = New-PesterContainer -Path ./Conformance/task-migrations/custom-history/Replay.Tests.ps1 -Data @{ FixturePath = 'Sandbox/Evidence/custom-history/proposals.json'; BeforePath = 'Sandbox/Evidence/custom-branch-review/before'; EvidencePath = 'Sandbox/Evidence/custom-history/full-replay' }
Invoke-Pester -Container $container -Output Detailed
```

Each task has 93 comparisons. Nine decision scenarios cross known and unknown release history with all write/message gate combinations and absent preference keys. Three additional cases inject metadata failure, history-write failure and an early return. These are boundary probes, not claims that original switches contain early returns. Forced first observation deliberately executes both matching action clauses.

The replay runs real PackageTask checks, decision commands, print rendering, history/state YAML writes and symlinks, message rendering, and post-switch FollowLog callbacks. Only dispatch, console rendering and console log output are intercepted. The tests check independent expected status flags and event ordering as well as before/after equality. Evidence records states, persisted YAML, rendered payloads and events.

Source-specific metadata expressions are opaque ordered stand-ins. Byte equality of the original metadata clause guards that boundary, but these tests do not prove upstream discovery or source parsing. Dry mode is on and submission is forbidden. None of these switches submits manifests, so this is a dry policy/effect comparison rather than a manifest-generation dry run. Contexts start with notifications disabled, as fresh runner contexts do.

Apply reruns a batch before checking all live originals and writing generated replacements. It accepts an already applied exact replacement, but refuses any other concurrent task edit. Report requires every recorded case and exact live staged bytes. Evidence goes to `Sandbox/Evidence/custom-history`.
