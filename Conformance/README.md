# Dumplings conformance fixtures

These cases exercise the [component refactor](../../Dumplings-Plans/component-refactor/README.md) across plugin loading, task execution, installer inspection and WinGet data processing. Run a replacement against the recorded inputs and expected outputs without regenerating its own expectations.

| Directory | What to compare |
| --- | --- |
| [flat-plugins](flat-plugins/) | Relocated installer backends, isolated source registration, client binding, and offline manifest and submission-policy replays. |
| [installer](installer/) | Which family owns the outer file, which nested installer is selected, and which metadata the current engine can substantiate. |
| [family-routing](family-routing/dispatch.v1.json) | Dispatch through the toolkit registry using synthetic family descriptors. The probe responses distinguish outer and nested evidence, ambiguity, unsupported operations and incomplete metadata. |
| [repository-validation](repository-validation/) | Allowed package-version changes between Git trees. File additions and deletions are interpreted relative to their version directory. |
| [manifest-sdk](manifest-sdk/) | Versioned JSON requests, document-set consistency diagnostics and exit codes from the standalone .NET CLI. See the [run instructions](../Toolkits/manifest/README.md). |
| [source-builder](source-builder/) | Opt-in incremental Rust v2 builder comparison using local synthetic manifests and SQLite. |
| [task-decisions](task-decisions/) | Status flags, update classifications and ordered effects of ordinary and tracked checks. |
| [task-state](task-state/) | A Telegram payload and manifest projection using either the context state or a caller-supplied replacement. The replacement deliberately omits the ambient `RealVersion`. |
| [task-migrations](task-migrations/) | Compare frozen task scripts and migrated scripts using the same source responses, installer bytes and local reference manifests. |

From the project root, with the recorded submodules checked out and the project's PowerShell dependencies installed:

```powershell
$result = Invoke-Pester -Path ./conformance -Output Detailed -PassThru
if ($result.Result -ne 'Passed') { throw 'Conformance replay failed.' }
```

Use PowerShell 7.4+ on Windows for the full baseline. For a quick task-only run, pass `./Conformance/task-decisions, ./Conformance/task-state` to `Invoke-Pester -Path`. The CCFLink baseline separately invokes detection, inspection and switch analysis on a 489 MB file and can take several minutes. Installer binaries stay in the durable fixture cache. An unavailable real file is a coverage gap; do not count a skipped replay as evidence. No replay requires an installer to run, a message to be delivered or a repository to be updated.

The [baseline inventory](../Utilities/Testing/Data/baseline.json) identifies the original checkout and its provisional work. The [explicit effects replay](task-decisions/ExplicitEffects.Tests.ps1) checks the public commands against the same ambient and replacement states used by the renderer and local manifest engine.

For the registry cases, supply an adapter scriptblock taking an ordered dictionary of synthetic registration definitions and a request dictionary. Start a fresh registry per invocation. A missing synthetic probe is a mismatch. Return a dictionary of observations, counting layout decodes on the outer artifact. The suite checks candidate sets without regard to order. These observations describe behavior rather than a wire response schema.

```powershell
$container = New-PesterContainer -Path ./Conformance/family-routing/Dispatch.Tests.ps1 -Data @{ Dispatch = $adapter }
Invoke-Pester -Container $container -Output Detailed
```

Ordinary discovery runs all nine order permutations through `Invoke-InstallerFamilyOperation`. Supply `Dispatch` only to replay another implementation.
