# Custom Action Replay

These fixtures cover two-clause `switch -Regex ($this.Check())` policies and three-clause policies whose first regex is exactly `New|Changed|Updated|Rollbacked`. The migration records comparison flags with `Get-DumplingsTaskUpdate -RecordCheck` and keeps the regex cascade, enrichment and print. It calls the individual effects against the task's current state, with `-FollowLog` for state notifications. Ordinary completion would change these policies, including the effects that deliberately run on rollback.

Run the reusable policy fixtures without a task snapshot:

```powershell
Invoke-Pester ./Conformance/task-migrations/custom-actions/Replay.Tests.ps1
```

Use a frozen copy of the legacy task tree to verify concrete migrations:

```powershell
./Conformance/task-migrations/custom-actions/Invoke-Batch.ps1 -BeforeRoot Sandbox/Evidence/custom-branch-review/before -EvidencePath Sandbox/Evidence/custom-actions
```

Add `-Apply` to write the proposed scripts after the entire replay passes. The gate rejects out-of-shape policies, earlier lifecycle effects, and nested effects it cannot account for. Current scripts must match the frozen source or the exact proposed output. The JSON report records the decision for every in-scope script.

Replay executes the extracted switch against the real PackageTask decision and effect commands. Discovery is supplied as data, and package-specific enrichment is replaced with a local success or failure fixture. Real state writes go to Pester's test drive. The Telegram queue and WinGet manifest entry points capture payloads without contacting external services. The replay checks dry submission routing and its state input; it does not build package manifests or validate a live upstream.
