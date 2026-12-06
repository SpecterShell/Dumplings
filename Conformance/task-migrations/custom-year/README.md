# Altova Year-Renaming Replay

This follow-up uses the 30 Altova holds from the original single-switch inventory. It does not amend that inventory or touch the three MobileTogether scripts. The original snapshot supplies the script text and the worktree supplies the task configuration.

The gate checks the shared legacy tail, stages a candidate with the original prefix intact, then replays both tails against a local reference manifest. The full case matrix runs on one representative of the identical tail. Every task also uses its own configured identifier in a dry rollover. The real submission path evaluates the `PackageName` scriptblock and writes the final manifests. Discovery, metadata, signature observation and the outgoing Telegram queue use fixtures. Installer bytes are synthetic and never executed.

Run from the repository root in a fresh PowerShell process. The parameterized `Capture.ps1` is intentionally outside default Pester discovery.

```powershell
./Conformance/task-migrations/custom-year/Invoke-Batch.ps1
./Conformance/task-migrations/custom-year/Invoke-Batch.ps1 -EvidencePath Sandbox/Evidence/custom-year/applied -Apply
```

Use a fresh evidence directory for each run. Apply reruns the gate, then checks the staged files, live scripts and configurations against their recorded hashes before touching the tasks. The report records each task's outcome. The observations contain the before and after manifests, states, logs and queue payloads.
