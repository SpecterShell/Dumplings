# Dumplings agent guide

This guide applies to `Dumplings` and its submodules (`Core`, `Modules/Dumplings.Plugins`) unless a nearer `AGENTS.md` overrides it. Structural invariants (encoding, module-wide `$ErrorActionPreference`, cross-plugin relative imports, GPL opt-in isolation, and secret ignores) are enforced by [Test-RepositoryGovernance.Tests.ps1](Utilities/Testing/Test-RepositoryGovernance.Tests.ps1) and [Test-DocumentationHygiene.ps1](Utilities/Testing/Test-DocumentationHygiene.ps1).

## Skills

Read the matching skill before domain work:

| Work | Skill |
| --- | --- |
| Installer identification, parsing, parser development, ARP evidence, or VM validation | [Analyze installers](.agents/skills/analyze-winget-installer/SKILL.md) |
| Manifest research, authoring, localization, validation, or submission | [Author manifests](.agents/skills/author-winget-manifest/SKILL.md) |
| Task creation, source discovery, state, Ice, debugging, or dry runs | [Author tasks](.agents/skills/author-dumplings-task/SKILL.md) |
| Plugin loading and shared networking, file, content, feed, browser, HTML, or YAML APIs | [Use functions](.agents/skills/use-dumplings-functions/SKILL.md) |
| Core framework (`Core/`), plugins (`Modules/Dumplings.Plugins/`), presets, testing, or releases | [Develop Core and plugins](.agents/skills/develop-dumplings-core-and-plugins/SKILL.md) |
| WinGet PR errors, installer availability, hash failures, or cleanup PRs | Both installer analysis and manifest authoring |

## Safety and evidence

- Use PowerShell 7.6+ from the Dumplings root unless targeting a submodule.
- Never execute an unknown installer or extracted payload on the host. Use static analysis on the host and an isolated VM for dynamic evidence; ask in group chat before using a shared VM and follow [vm-validation.md](.agents/skills/analyze-winget-installer/references/workflows/vm-validation.md). Stop and warn on malware alerts.
- Do not invent metadata, registry values, switches, binary-field meanings, or runtime behavior. Preserve unresolved evidence and prefer installed ARP evidence when reachable.
- Keep secrets local (`.env`, `Secret.yaml`) and scratch outputs in ignored `Sandbox/` or `Outputs/`.

## Repository and task boundaries

- Inspect root plus every affected submodule (`git -C Core status --short`, `git -C Modules/Dumplings.Plugins status --short`) before editing. Commit inside submodules before updating the root pointer; never add yourself as an author.
- Leave `Tasks/` untouched unless explicitly requested; never broadly reformat `Tasks/`.
- Keep parser code with its family owner, shared mechanics in `Installer.Toolkit`, and GPL backends strictly opt-in under `Presets/gpl-parsers.yaml`. Preserve `THIRD-PARTY-NOTICES.md`.
- Task checks with `-Dry` do not disable legacy state writes or messaging; always pair initial checks with `-EnableWrite $false -EnableMessage $false -EnableSubmit $false`.
- Use `Use-Mutex`, `Use-Semaphore`, or `Use-Monitor` (`Core/Libraries/Synchronization.psm1`) instead of raw synchronization primitives in tasks. Declare cross-task ordering via `DependsOn`, not `$Global:DumplingsStorage`.
- Guard managed source loading against repeated imports across worker runspaces, target the owning module with `Mock -ModuleName` in Pester, and report tests run, skipped fixtures, and remaining validation gaps.
