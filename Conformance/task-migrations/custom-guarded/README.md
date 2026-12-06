# Custom guarded task migrations

This tooling owns only the 74 frozen scripts in the evidence inventory. Each had exactly three switch clauses with the regex values `New|Changed|Updated`, `Changed|Updated`, and `Updated`. Alternate and test scripts count separately.

`Prepare.ps1` freezes the live files and groups their workflows. It stages self-contained major-version gates, manual-submission warnings, and archive resubmissions. Source-dependent gates, identity changes, deferred downloads and custom enrichment remain unchanged. No lock-bearing switch was in this inventory.

The rewrite records the ordinary decision with `-RecordCheck` and retains the regex switch, its input string, clause bodies and execution order. It replaces the write, message and submission wrappers with explicit commands. Messaging uses `-FollowLog`, including when transport is disabled. Custom workflows do not use completion, which would schedule duplicate effects.

`Compare.ps1` verifies each complete proposal against the supported rewrite, then runs `Replay.Tests.ps1` in workflow batches. Discovery is not executed. Unchanged enrichment is replaced with a success/failure probe. Submission guards and archive branches execute verbatim. The real checker, state writer, renderer, message deduplication, log following, session resets and submission claims run against temporary fixtures. Queue transport, manifest generation and signer observation are stubbed. Internet requests fail closed.

Each script has 46 comparisons. These cover nine state cases with matching/rejected guards and enabled/disabled effects, six failure/skip cases, and four invalid-state cases. Observations compare state, prior state, flags, logs, persisted YAML, queued text, submitted versions, claims and errors. Independent expectations check flags, writes, submission counts, log following and rejection paths. Enrichment success does not validate the publisher's current metadata or installer binaries.

Normal Pester discovery needs no parameters. When `Policies` is omitted, `Replay.Tests.ps1` loads three small synthetic fixtures from `RepresentativePolicies.ps1`: a major-version gate, a manual-submission warning and archive resubmission. Each runs the same 46 comparisons, for 138 standalone comparisons. These fixtures contain no vendor discovery code or full task scripts. An explicitly supplied `Policies` array bypasses the defaults, so `Compare.ps1` keeps its existing per-task comparisons unchanged.

Run from the repository root with PowerShell 7.4 or later:

```powershell
Invoke-Pester ./Conformance/task-migrations/custom-guarded
./Conformance/task-migrations/custom-guarded/Prepare.ps1 -RunDirectory Sandbox/Evidence/custom-guarded/new-run
./Conformance/task-migrations/custom-guarded/Compare.ps1 -RunDirectory Sandbox/Evidence/custom-guarded/new-run
Invoke-Pester ./Conformance/task-migrations/custom-guarded/Policy.Tests.ps1
./Conformance/task-migrations/custom-guarded/Apply.ps1 -RunDirectory Sandbox/Evidence/custom-guarded/new-run
./Conformance/task-migrations/custom-guarded/Verify.ps1 -RunDirectory Sandbox/Evidence/custom-guarded/new-run
```

Apply rejects changed source bytes, incomplete results and unsupported rewrites. Failed comparisons remain unchanged. Verify checks all owned files and compares their frozen baselines with `Sandbox/Evidence/custom-branch-review/before`. No module edits or commits are part of this workflow.
