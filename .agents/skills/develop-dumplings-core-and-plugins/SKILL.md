---
name: develop-dumplings-core-and-plugins
description: Develop, extend, refactor, test, and release changes to the Dumplings Core framework, Modules/Dumplings.Plugins plugins, Presets, and Utilities/Testing tooling. Use when modifying Core runtime/host/worker/IPC/preset code, creating or refactoring plugins, wiring services or lifecycle hooks, writing managed C# sources, running cross-platform Windows and WSL2 regressions, or shipping submodule-first releases.
---

# Develop Dumplings Core and plugins

## Runtime

Use PowerShell 7.6 LTS (`pwsh`) from the Dumplings repository root unless explicitly targeting `Core/` or `Modules/Dumplings.Plugins/`. Never add PowerShell 7.4 or `.NET 8` compatibility workarounds.

## Hard gates

A framework or plugin change is incomplete until all of the following hold:

1. Inspect `git status --short` in root, `Core`, and `Modules/Dumplings.Plugins` before editing. Never modify, revert, stage, or commit unrelated dirty files or external worktrees.
2. Run focused and component offline regressions plus governance and lint checks:

```powershell
.\Utilities\Testing\Invoke-Regression.ps1 -Component Core
.\Utilities\Testing\Invoke-Regression.ps1 -Component Plugins -Offline
Invoke-Pester .\Utilities\Testing\Test-RepositoryGovernance.Tests.ps1
Invoke-ScriptAnalyzer -Path <touched-files> -Settings .\Utilities\Testing\PSScriptAnalyzerSettings.psd1
.\Utilities\Testing\Test-DocumentationHygiene.ps1 -Path <touched-markdown>
```

3. For changes affecting `Core/`, cross-platform plugins, path handling, process/IPC, synchronization, or networking, validate in an isolated Linux copy inside WSL2 (never directly on `/mnt/c/...`) and delete the temporary copy afterward.
4. When tracked source, preset, or `.agents/skills/**/*.yaml` files change in root, regenerate and verify the component inventory with `.\Utilities\Testing\Get-ComponentInventory.ps1` and `.\Utilities\Testing\Get-ComponentInventory.ps1 -Check`.
5. Commit and push inside affected submodules (`Core`, `Modules/Dumplings.Plugins`) before bumping root pointers. Never add yourself as an author or co-author.

## Workflow

Read only the references needed for the current change:

- [Architecture and boundaries](references/architecture-and-boundaries.md): 3-repo ownership, preset composition, mechanically enforced governance guards, and pragmatic design principles.
- [Plugin authoring](references/plugin-authoring.md): `Plugin.psd1`, `Activation` modes, `Initialize.ps1` vs `Runtime.ps1`, service bindings, task/source/installer/RPC extension points, managed C# caching, and standalone exports.
- [Core runtime and concurrency](references/core-runtime-and-concurrency.md): Cordis host boot, `ThreadJob` vs `ProcessWorker` IPC, lifecycle hooks, runspace isolation, `Synchronization.psm1`, timeouts, and `Network.Http` resilience.
- [PowerShell conventions](references/powershell-conventions.md): encoding/CRLF, OTBS formatting, `StrictMode` v3, `IDictionary` interface-cast dispatch, unary-comma returns, Pester `Mock -ModuleName`, and cold-safe tab completion.
- [Testing and release](references/testing-and-release.md): Windows test matrix, isolated WSL2 verification, component inventory refresh, and clean submodule-first release procedures.

Use [`$use-dumplings-functions`](../use-dumplings-functions/SKILL.md) for consuming existing helper APIs and loading presets, [`$author-dumplings-task`](../author-dumplings-task/SKILL.md) for `Tasks/` authoring, and [`$analyze-winget-installer`](../analyze-winget-installer/SKILL.md) (`references/parser-development/workflow.md`) for installer binary-format parser internals.

## Core design rules

- Keep ownership explicit: put reusable mechanics in a named owning plugin (such as `Installer.Toolkit` or `Network.Http`), format specifics in their family plugin, and task-specific logic in `Tasks/`. Never create an unowned `Shared/` folder.
- Keep code pragmatic: prefer PowerShell 7.6+ and bundled .NET APIs (`System.Text.Json`, `Newtonsoft.Json`, `Uri`, `HttpClient`, `Security.Cryptography`) over handmade parsers. When non-critical line-oriented inputs contain malformed entries, log a warning and skip them rather than inventing custom grammars.
- Never execute unknown installers or extracted payloads on the host. Keep live network calls and real-installer execution out of unit tests.
- Report exact commands run, pass/skip counts (separating skipped real fixtures), and any remaining validation gaps before finishing.
