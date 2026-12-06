# Ordinary task batches

Stage the scripts in a new evidence directory. Preparation does not change `Tasks`. The inventory records a reason for every switch it leaves alone.

These tools preserve the original switch-to-effects migration format. The offline checks run the frozen suffix against the legacy receiver and pass a data context to the current suffix. They do not rewrite the staged scripts. Do not use the historical apply command below to install `$this`-based scripts into a checkout that requires `param($Context)`.

```powershell
$run = Join-Path $PWD "Sandbox/Evidence/task-batch-migration/$([guid]::NewGuid())"
./Conformance/task-migrations/ordinary-batches/Prepare-Batches.ps1 -RunDirectory $run
$batches = @(Get-ChildItem -LiteralPath $run -Directory -Filter 'batch-*' | Sort-Object Name)
./Conformance/task-migrations/ordinary-batches/Compare-Historical.ps1 -InputDirectory $batches.FullName
foreach ($batch in $batches) { ./Conformance/task-migrations/ordinary-batches/Apply-Batch.ps1 -InputDirectory $batch.FullName }
```

The converter accepts a terminal three-clause switch with the ordinary print/write, message and submit policy. It keeps discovery and enrichment in the task's own scope. This matters for tasks that hold references to installer entries while filling metadata. The opted-in check records logs and status before enrichment, including when enrichment throws.

Each proposed change has two offline checks:

- `Compare-Batch.ps1` parses both scripts. It verifies the discovery text, branch structure, retained enrichment and explicit completion target before replacing provider-dependent enrichment with a fixture. It runs each distinct resulting policy pair against the ordinary decision cases. The observations include action order, written state and both message renderings. Identical policy pairs need only one replay per batch.
- `Compare-Historical.ps1` uses each task's own `Config.yaml` and `State.yaml` for a forced update. It compares the before/after release state that would be written and submitted, status, logs, and rendered notifications. Neither check contacts vendors or runs installers.

`Apply-Batch.ps1` reruns the structural and policy check, requires a passing historical projection, and checks the original and candidate hashes before copying any files in a batch. Missing histories, failed comparisons and unrecognized branches do not qualify. Inspect `inventory.csv` for structural exclusions and each batch's `historical-results.json` for package-specific outcomes.

These comparisons cover task decisions and submission inputs. The [ordinary samples](../ordinary-samples/README.md) also run the complete task scripts and dry manifest writer against fixed provider responses. [Tracked tasks](../tracked-batches/README.md) have a separate replay because their version readers, validator history and file ownership participate in the decision.

To replay after migration, pass `-TaskRoot` pointing to the `Tasks` directory of a separate pre-migration checkout. Run the comparison scripts without applying. During this rollout the two pilot tasks already used the new commands. The remaining 4,415 ordinary scripts yielded 3,798 verified migrations. Of the 617 left alone, 582 had custom status branches or effects. The others had unverified control flow or input, including two disabled tasks with no saved state.
