# Offline task migration replay

For the bulk rollout, see [ordinary batches](ordinary-batches/README.md), [custom branch policies](custom/README.md), [full ordinary sample runs](ordinary-samples/README.md) and [tracked batches](tracked-batches/README.md). The replay below covers the two pilot tasks.

Run these commands from the Dumplings root in separate PowerShell processes. Install the repository's usual PowerShell modules and Pester first. The state writer must be able to create a symbolic link. The harness uses Core's provider binding without starting the runner or loading its credentials.

```powershell
pwsh -NoProfile -File .\Conformance\task-migrations\Replay.ps1 -Phase Before
pwsh -NoProfile -File .\Conformance\task-migrations\Replay.ps1 -Phase Control
# Only after both task migrations:
pwsh -NoProfile -File .\Conformance\task-migrations\Replay.ps1 -Phase Compare
```

`Before` runs the frozen copies and creates `Sandbox/Evidence/task-migrations/before.json` once. Keep that file and its capture directory through migration. `Control` requires both live scripts to match their frozen copies. `Compare` requires both to differ and runs them with their live configs. Each run makes a fresh evidence directory. `Compare` reads the original oracle and verifies its fixture hashes even when the capture code has changed. It records the current capture code hashes separately and never rewrites the oracle. The separate switch and tracking oracle in [LegacyOracle.Tests.ps1](../task-decisions/LegacyOracle.Tests.ps1) always runs the frozen copies.

## Prism Source Replay

Use `-PrismSource` to compare only the source provider migration. `Before` uses the [frozen script and config](prism-source/baseline) from just before Prism switched providers. No previous capture is required. The nine cases use the same release, prior state, installer bytes, and reference manifests in both phases.

```powershell
pwsh -NoProfile -File .\Conformance\task-migrations\Replay.ps1 -PrismSource -Phase Before
pwsh -NoProfile -File .\Conformance\task-migrations\Replay.ps1 -PrismSource -Phase Compare
```

In `Compare`, the replay registers `github-release` through PackageModule's startup hook and resolves live Prism's `Source` config. Its task scope is active only during each Prism case. The GitHub call returns the local fixture, and a separate test checks that the provider returns that same object. Installer selection still runs in the task. `-PrismSource` accepts no differences in observations or manifest hashes. For a different set of fixtures, pass the same new path under `Sandbox/Evidence` as `-EvidenceRoot` to both commands.

## Staged Prism Replay

```powershell
$stage = & .\Utilities\Testing\New-DumplingsGitHubReleaseStage.ps1 -Destination ".\Sandbox\Evidence\qyzhg.Prism-staged\stage-$([guid]::NewGuid())"
pwsh -NoProfile -File .\Conformance\task-migrations\prism-source\Replay-Staged.ps1 -StageRoot $stage.FullName
```

Each run creates a fresh `Sandbox/Evidence/qyzhg.Prism-staged/run-<id>` with its own before and compare captures. It does not use or rewrite earlier baselines. In the compare phase, each task source call starts a separate PowerShell process. That process uses Core to run the staged registrar, validate the migrated config, bind the staged client, and invoke the staged reader. Only the client command is replaced, in its own module scope, and the fixture is served only to the staged reader at the expected URI. Each `source-proof.json` records the paths, process ID, request and release types. PackageModule is bootstrapped only in the separate package replay for the task model and dry manifest pipeline. Its provider startup hook is not used.

The package replay checks that the release survives the process handoff with the same types, including the UTC `DateTime`. The comparator requires equal release values, decision candidates, final state, ordered effects, manifest paths and hashes. It then reads both versions of each manifest and compares the bytes. A successful run writes `parity.json` linking the two indices. This exercises staged lookup and the dry pipeline, not live HTTP, installer execution, real submissions or message delivery.

## Inputs

The legacy Prism script has SHA-256 `2551023BF3F0B89181CCD43ED2367C19A241B985CCFBC93BDC64783FA15BE58A`; ABC has `E910F0DAECEE018504217346DB2ED9A5AB9D0EEA0DB2413273898374BD823C53` (Windows checkout bytes). The nine ordinary and eight tracked cases are the [task decision fixtures](../task-decisions). The harness overrides Prism's empty release body with `Fixed **offline** replay.` to exercise Markdown extraction and both locale entries. Each case starts with its own prior state or no state file, its package identifier, and the fixture's force and version-only settings.

The eight reference YAML files under `reference/manifests` came from the local winget-pkgs checkout at `da7953990d5120706510951fa42dcf4f9f7e4a69`, versions `qyzhg.Prism/0.9.20` and `ABC.PowerExtension/1.0`. Their [license](reference/LICENSE) accompanies them. Each index records the reference, decision fixture and frozen script hashes. Later runs also record the PackageModule HEAD and pre-run hashes of modified or untracked PowerShell runtime sources. The original capture recorded HEAD but did not record those dirty source hashes. The original result is evidence about task scripts on that working tree, not an independent baseline of the pre-refactor framework.

## What Is Compared

Only the legacy capture runs the script with a `PackageTask` class receiver. `Compare` registers the PackageModule task factories, asks Core for a provider context and invokes each migrated script with `-Context`. Write, message and submit are enabled against disposable task directories, an in-memory queue recorder and the production dry submission path. The manifest updater reads local reference manifests and synthetic installer bytes, then generates and validates YAML before returning at the dry gate. Signer history uses a fixed unsigned observation without calling the OS trust service.

Each `observed.json` captures the final in-memory state, ordered status and task log, printed Markdown before terminal rendering, every queue request (text, Markdown flag, queue key and session key), and the ordered release/probe/download/version-reader, print/write/queue/submit, manifest-download/date and dry-return events. It also contains the parsed final `State.yaml` and release log, plus each generated manifest's relative path and SHA-256. The actual YAML files remain beside the observation. A no-write case with prior state still compares that state on disk.

JSON object key order is immaterial; array order, strings, missing keys, nulls and empty collections must match. Manifest paths and byte hashes must match exactly. Log filenames contain wall-clock timestamps, so state/log YAML content is compared structurally without its filename, layout or link metadata. The updater's copyright year is fixed at 2026. Host ANSI rendering, verbose console output, filesystem timestamps and internal ticket identities are outside the comparison.

The 2026-12-03 baseline and unchanged-script control passed all 17 cases: 10 prints, 12 writes, 50 queue requests and 28 YAML files across seven submissions. Captured on PowerShell 7.6.10 and Pester 6.2.0. The original baseline index SHA-256 was `A092A933537EBD141ECF4BF7C76A380EC1A907DD97FFD9F8D804E26F574AA360` (includes its machine-local capture path). A successful control only demonstrates reproducibility before migration.

ABC's lower-version baseline includes the rejected file's signer in transient `state.InstallerSignatures` and one signer-initialization log entry. Completion should not adopt signer history from a rejected download. Only in `Compare`, the harness checks the exact prior schema, variant key, unsigned observation, baseline and first log message. It removes that record and first message from an in-memory copy of this one expected case, then requires the entire migrated case to match. The rollback warning, tracking log, discovered installer, prior state on disk and every effect are still compared. Both raw indices retain their actual values.

After migration, 16 cases matched without adjustment; ABC's lower-version case matched with exactly the two removals above. All seven dry submissions produced the same 28 named files (13 distinct byte hashes), and all 50 queue payloads matched. Each run writes `manifests.sha256` beside its raw index: SHA-256, two spaces, case-relative manifest path including task and scenario, sorted by ordinal line value, UTF-8 with LF endings. Identical manifest contents in different cases still get separate lines.

## Limits

All known network paths for these scripts are replaced locally: release lookup, installer transfer, headers and GitHub identity. ABC's real URI is part of its tracking identity but is never fetched. Its version reader uses the fixture bytes before the colon. Prism uses distinct synthetic bytes for the two URLs. This replay exercises script execution and the dry manifest path, not live provider compatibility, PE/MSI parsing, real signer verification, a native WinGet installation, message delivery, GitHub operations, or runner hooks. It is not a network sandbox for arbitrary scripts. Review new I/O before replaying a different task.
