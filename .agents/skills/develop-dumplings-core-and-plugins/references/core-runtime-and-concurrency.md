# Core runtime and concurrency

See [Core README](../../../../Core/README.md) for the complete library table, CLI parameters, and standalone `PluginRuntime.psm1` examples. This reference focuses on runtime invariants when modifying `Core/` or writing multi-worker-safe plugins.

## Boot and execution pipeline

1. `Core/Host.ps1` (or the `Core/Index.ps1` task-runner shim) calls `Start-DumplingsHost` (`Core/Libraries/Host.psm1`).
2. `Host.psm1` composes `Preset.yaml` plus optional `-PatchPath` overlays via `PluginPreset.psm1` and `PluginStore.psm1` (exit early on `-DumpConfig`).
3. Host-activated plugins (`Host.Environment`, `Host.Preferences`, `Host.Secrets`, `Host.Logging`, `Host.Telemetry`, `Runner.TaskLoop`) bootstrap runner globals (`$Global:DumplingsRoot`, `DumplingsPreference`, `DumplingsSecret`, `DumplingsStorage`, `DumplingsSessionStorage`, `DumplingsCache`, `DumplingsOutput`).
4. `Runner.TaskLoop` invokes `Invoke-DumplingsTaskLoop` (`Core/Libraries/TaskLoop.psm1`), which plans task dependencies (`TaskDependency.psm1`), seals `ProviderRegistry` after `providers:register` / `runner:starting`, fires `task-loop:planned`, and dispatches ready tasks.

## Worker isolation modes

| Mode | Entrypoint | State & IPC | Timeout semantics |
| --- | --- | --- | --- |
| Inline (`-ThrottleLimit 1`) | Coordinator runspace | Shares coordinator runspace directly | Whole-run `Timeout` does not wrap inline execution |
| `ThreadJob` (default, `-ThrottleLimit > 1`) | `Core/Worker.ps1` | Shared `$Global:DumplingsStorage`; worker-local `$Global:DumplingsSessionStorage` and worker-owned `DefaultParameterDictionary` | `Timeout` limits whole-run coordinator wait (seconds, default `3000`) |
| `Process` (`-WorkerIsolation Process`) | `Core/ProcessWorker.ps1` | Isolated child `pwsh` process per task; worker-local `ProviderRegistry` populated via `providers:register`; cross-process handoff via `Publish-DumplingsTaskExport` / `Get-DumplingsTaskExport` and `CoordinatorRpc.psm1` | Per-task `Timeout` deadline; kills process tree on timeout and fires `worker:process-exited` in coordinator |

When designing a feature that aggregates run-wide state (rate-limit leases, status reports, queued messages, exclusive claims), design for **both** `ThreadJob` (in-process shared storage) and `Process` (Coordinator RPC + `worker:process-exited` cleanup).

## Lifecycle hooks and failure semantics

| Event | Where | Order & error contract |
| --- | --- | --- |
| `providers:register` | Coordinator & each `ProcessWorker` | Dependency order; stops on first error; runs before `$Registry.Seal()` |
| `runner:starting` | Coordinator, once | Dependency order; stops on first error; `CoordinatorRpc` broker available here |
| `task-loop:planned` | Coordinator, once | Dependency order; validates planned tasks against sealed providers |
| `worker:starting` | Every worker | Dependency order; stops on first error |
| `task:before` | Worker / task runtime | Dependency order; stops on first error |
| `task:after` | Worker / task runtime | Reverse order; runs even if task skipped or threw; attempts every handler and aggregates failures |
| `task:completed` | Worker, after scope disposal | Observer-only (`Outcome`, `InvocationError`); observer errors warn without changing task outcome |
| `worker:stopping` | Every worker | Reverse order; attempts every handler |
| `worker:process-exited` | Coordinator (`Process` mode) | Fires when a child process exits or times out so plugins reclaim leases and synthesize timeout status |
| `worker:before-forced-stop` | Coordinator, forced shutdown | Captures diagnostics and stops resources before terminating active workers |
| `runner:stopping` | Coordinator, once | Reverse order; drains queues, flushes status reports, disposes shared resources |

Cleanup handlers (`task:after`, `worker:stopping`, `runner:stopping`, `$Context.Effect` undo blocks) must stay idempotent across normal completion, exceptions, and forced shutdown.

## Runspace isolation and synchronization

- **Never pass live PowerShell objects across runspaces**: Do not pass a `PluginRuntime`, `$Context`, scriptblock, continuation, or runspace-bound service through `$Global:DumplingsStorage` or `$using:`. Pass plain configuration, file paths, or detached copies (`Copy-DumplingsDetachedPayload` / `Data.Conversion`).
- **Start-ThreadJob parameters**: Pass explicit `-ArgumentList` + `param(...)` instead of `$using:` when spawning worker runspaces.
- **Synchronization primitives**: Always use `Use-Mutex`, `Use-Semaphore`, or `Use-Monitor` from [Synchronization.psm1](../../../../Core/Libraries/Synchronization.psm1) (POSIX-safe, releases ownership in `finally`) rather than raw `.NET` locks or unguarded mutexes.
- **Cross-task ordering**: Use `DependsOn` (or `Publish-DumplingsTaskExport` / `Get-DumplingsTaskExport` for producer-to-consumer payloads), never polling or ad-hoc coordination through `$Global:DumplingsStorage`.
- **Dynamic tasks**: `Add-DumplingsTask` deep-copies payloads and recompiles script text in the executing worker so dynamic child tasks work identically under `ThreadJob` and `Process` modes within `MaxDynamicDepth` and `MaxDynamicTasks`.
- **Managed async hooks (`$Context.OnAsync`)**: Handlers must implement `Dumplings.Core.IAsyncPluginHookHandler` in C#, never depend on a PowerShell runspace, and honor `CancellationToken` cooperatively so runtime disposal cannot hang.

## Shared HTTP resilience (`Network.Http`)

All rate-limited or retryable HTTP calls across plugins (GitHub, Telegram, Matrix, downloads, web fetches) should build on [Network.Http](../../../../Modules/Dumplings.Plugins/Plugins/Network.Http/README.md) rather than inventing ad-hoc retry loops:

- **Atomic multi-bucket rate limiting**: `NetworkRateLimiter` coordinates concurrency, start/completion spacing, rolling windows, and monotonic shared cooldowns across both `ThreadJob` and `ProcessWorker` (via non-blocking Coordinator RPC).
- **Crash-safe leases**: `LeaseDurationSeconds` (minimum 30s, default 180s) must exceed the combined `ConnectionTimeoutSeconds + OperationTimeoutSeconds` of the protected call. Exited/timed-out child processes are reclaimed via `worker:process-exited`.
- **Bounded `Retry-After` handling**: Use `Resolve-HttpRetryAfterSeconds`, `Resolve-HttpRateLimitResetSeconds`, and `Test-NetworkRetryDelayBudget` so a server returning a multi-hour or 1-day `Retry-After` fails fast instead of blocking a worker indefinitely.
- **Disable native session retries when managing retries**: Call `Disable-WebSessionNativeRetry` on reused `WebRequestSession` objects, because PowerShell retains positive `MaximumRetryCount` across requests even when `-MaximumRetryCount 0` is passed.
- **`HttpClient.Timeout` exception shape**: In .NET, `HttpClient.Timeout` throws `TaskCanceledException` with `CancellationToken.IsCancellationRequested == $true` wrapping an inner `TimeoutException`. Check for `TimeoutException` (or distinguish against your own caller `CancellationToken`) rather than treating `IsCancellationRequested` alone as user cancellation.
