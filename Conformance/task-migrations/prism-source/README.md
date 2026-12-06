# Flat-only Prism replay

Build a stage and run the replay from the repository root. The host needs PowerShell 7.4 or later, powershell-yaml, PowerHTML and thread jobs before starting.

```powershell
$stage = ./Utilities/Testing/New-DumplingsPluginStage.ps1 -Plugin Task.Package, Source.GitHubRelease, Content.Html, Content.Format -Destination (Join-Path 'Sandbox/Evidence/qyzhg.Prism-flat' "stage-$([guid]::NewGuid())")
./Conformance/task-migrations/prism-source/Replay-Flat.ps1 -StageRoot $stage.FullName
```

The default is the nine cases in `ordinary.v1.json`. For a shorter smoke run, pass `-Case updated-and-changed` to the replay. Each case gets separate projects for the frozen script and current provider task, with copies of the same release response, prior state and local WinGet reference manifests. The frozen script is copied unchanged. A test entry script supplies its historical `$this` receiver from Core's normal package context. The provider task uses the unmodified task script and Core's staged source binding.

The replay copies the input stage before adding fixture hooks. It verifies that Core loads package, task effect, content and WinGet commands from that installation in the serial runspace and in two real thread-job runspaces. The provider case must call the staged release reader and its bound client in the worker. Fixtures replace release and repository I/O, installer downloads, signer observation and notification delivery. Task decisions, message rendering, manifest generation, hashing and validation run before the submission dry gate. The replay checks the ordinary write decision separately from persistence. The provider runs with writes enabled to exercise its v2 dry gate; the frozen legacy run disables writes because its state writer predates that gate. Both must leave task YAML unchanged. No installer runs and no manifest or message leaves the host.

Each case compares release state, signer observations, status, diagnostics, effect order, rendered output, queue requests and local YAML with the frozen serial run. Signer observations are compared separately because v1 mirrors their history into release state and v2 keeps it separate. The manifest comparison checks file paths, hashes and bytes. Evidence, logs and worker provenance stay under `Sandbox/Evidence/qyzhg.Prism-flat` by default. This replay is separate from `Replay-Staged.ps1`, which isolates the source provider rather than running the whole task inside a flat Core installation.
