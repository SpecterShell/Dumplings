# Single-clause task migration

This rollout owns the 386 scripts in the frozen custom-branch inventory with exactly one explicit `Updated|Rollbacked` switch clause. PowerShell represents `default` separately. The tool leaves discovery and early-return branches untouched. It also leaves nonterminal switches, identifier and locale rewrites, conditional submissions, and the partial-installer guard on the legacy path.

For the plain lifecycle, the rewrite retains both case comments, runs the default diagnostic and sets `IgnorePRCheck` only when the status does not match, then runs the common effects once. Cache-bust branches retain the switch and update URLs between writing and messaging. The scoped effects use the active task rather than a detached override, so they see the release as it stood at each legacy call. `-FollowLog` keeps later log notifications active. The rewrite does not call ordinary completion because that would suppress these tasks' intentional rollback effects.

Run each command in a fresh PowerShell process from the repository root. Both replays need the repository's usual dependencies and permission to create the temporary state symlink.

```powershell
$tool = './Conformance/task-migrations/custom-single'
pwsh -NoProfile -File "$tool/Test-Migration.ps1"
```

The focused test runs on a fresh checkout with two synthetic lifecycle fragments, one plain and one with a cache-bust step. It needs no historical baseline. It writes scratch files and `results.json` to a unique directory under the OS temp directory by default. Pass `-OutputRoot` to put that directory elsewhere.

The historical migration replay requires the frozen `before` tree and its `inventory.csv` under `Sandbox/Evidence/custom-branch-review`. Existing batch reports retain the tool fingerprint recorded at verification time.

```powershell
pwsh -NoProfile -File "$tool/Invoke-Migration.ps1" -Phase Prepare
pwsh -NoProfile -File "$tool/Invoke-Migration.ps1" -Phase Verify -Batch 1
pwsh -NoProfile -File "$tool/Invoke-Migration.ps1" -Phase Apply -Batch 1
# Repeat Verify and Apply for the remaining numbered batches, then audit.
pwsh -NoProfile -File "$tool/Invoke-Migration.ps1" -Phase Audit
```

`Prepare` writes the scoped inventory once. `Verify` checks each frozen and live source hash, stages its exact rewrite, and records legacy observations before executing the proposed suffix. Byte-identical suffixes share a replay within a batch. `Apply` checks the source, staged output, inventory and runtime fingerprints before copying any file in that batch. `Audit` checks the final live hashes for migrated and retained files. The inventory, reports, staged scripts and raw observations live in `Sandbox/Evidence/custom-single`. An existing batch directory is not overwritten.

Replay executes the actual lifecycle suffix with a real `PackageTask` and the production decision, rendering, state writer, queue policy and submission entry point. It records state, prior state, installers, locale, configuration and logs at the action boundaries. It checks the written YAML and state link on rollback and the default route. The recorder stands in for signer observation, delivery and the manifest engine; it never runs discovery, downloads an installer, or contacts a remote. Tests exercise forced and first observations at the suffix boundary even though many full tasks return earlier for those inputs. The prefix is checked for source preservation, not replayed.

All 41 legacy dispositions stay in this inventory. Separate rollouts own the live Altova year-policy scripts (30) and nonterminal switches (8). This audit checks their frozen originals and records live drift for the integrated ledger. It still requires the other three retained files to match their original live hashes.

The mutation tests independently exercise a rollback routed into default, lost log following, a dropped submission, missing recorded status, a lost or reordered URL mutation, and an early return. They also check rejection of unsupported legacy source and disabled transport with log following still enabled.
