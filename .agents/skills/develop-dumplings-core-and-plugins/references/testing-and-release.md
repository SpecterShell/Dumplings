# Testing and release

See [Utilities/Testing/README.md](../../../../Utilities/Testing/README.md) for benchmarking (`Measure-Dumplings.ps1`), staged conformance replays, and fixture cache configuration.

## Windows verification matrix

Run from the Dumplings repository root in PowerShell 7.6 LTS:

```powershell
# Fast targeted iteration during development
.\Utilities\Testing\Invoke-Regression.ps1 -Component Core -Container PluginRuntime.Tests.ps1
.\Utilities\Testing\Invoke-Regression.ps1 -Component Plugins -Offline -Container NetworkHttp.Tests.ps1

# Full offline component regressions (writes reports under Outputs/Tests)
.\Utilities\Testing\Invoke-Regression.ps1 -Component Core
.\Utilities\Testing\Invoke-Regression.ps1 -Component Plugins -Offline

# Repository governance & inventory tests
Invoke-Pester .\Utilities\Testing\Test-RepositoryGovernance.Tests.ps1
Invoke-Pester .\Utilities\Testing\Get-ComponentInventory.Tests.ps1

# Static analysis & documentation hygiene
Invoke-ScriptAnalyzer -Path <touched-ps-files> -Settings .\Utilities\Testing\PSScriptAnalyzerSettings.psd1
.\Utilities\Testing\Test-DocumentationHygiene.ps1 -Path <touched-md-files-or-dirs>

# Standalone parser store smoke check (when modifying parser plugins)
pwsh -NoProfile -File .\Modules\Dumplings.Plugins\Utilities\Test-PluginCheckout.ps1 -ParsersOnly
```

Always check `git diff --check` in every touched repository before committing.

## Component inventory refresh

[Get-ComponentInventory.ps1](../../../../Utilities/Testing/Get-ComponentInventory.ps1) indexes tracked files across `Core`, `Modules/Dumplings.Plugins`, `Presets/`, `Preset.yaml`, `Utilities/`, `.github/`, and `.agents/skills/**/*.yaml` into `Utilities/Testing/Data/inventory/`.

Whenever you add, rename, delete, or change exported commands/presets/skill YAML in a commit that lands in the root repository:

```powershell
.\Utilities\Testing\Get-ComponentInventory.ps1
.\Utilities\Testing\Get-ComponentInventory.ps1 -Check
```

Both commands must exit `0` cleanly before committing in root.

## Isolated Linux / WSL2 verification

Validate Linux behavior whenever changes touch `Core/`, cross-platform plugins, path handling, process/IPC, synchronization, networking, or Pester suites expected to run on Linux CI runners.

**Never run WSL tests directly against the Windows checkout under `/mnt/c/...`.** Copy an independent snapshot into the Linux ext4 filesystem inside WSL2, test there, and remove the temporary directory afterward:

```powershell
# 1. Stage an isolated copy inside WSL2 ext4
# IMPORTANT: anchor ./Tasks so Plugins/Task.Commands/Libraries/Tasks is NOT excluded!
$WslDir = "/tmp/dumplings-wsl-verify-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
wsl -d archlinux -- bash -lc "mkdir -p '$WslDir'"
tar --exclude='.git' --exclude='./Sandbox' --exclude='./Outputs' --exclude='./Tasks' -cf - . |
  wsl -d archlinux -- bash -lc "tar -xf - -C '$WslDir'"

# 2. Run Core + Plugins offline regressions + governance on Linux pwsh 7.6+
wsl -d archlinux -- bash -lc "cd '$WslDir' && /home/spectershell/.local/pwsh/pwsh -NoProfile -Command '
  ./Utilities/Testing/Invoke-Regression.ps1 -Component Core
  ./Utilities/Testing/Invoke-Regression.ps1 -Component Plugins -Offline
  Invoke-Pester ./Utilities/Testing/Test-RepositoryGovernance.Tests.ps1 -CI
'"

# 3. Clean up the temporary WSL2 copy
wsl -d archlinux -- bash -lc "rm -rf '$WslDir'"
```

Adjust the WSL distro name or `pwsh` path if your environment differs, and verify no leftover `/tmp/dumplings-*` directories remain after validation.

## Submodule-first Git and release workflow

### 1. Inspect every repository before editing and committing

```powershell
git status --short
git -C Core status --short
git -C Modules/Dumplings.Plugins status --short
git worktree list
```

Leave pre-existing unrelated dirty files and external worktrees untouched. Never revert, stage, or commit someone else's work-in-progress files.

### 2. Commit and push submodules first

Commit and push inside `Core` and/or `Modules/Dumplings.Plugins` before referencing the new commits from the root repository:

```powershell
git -C Core add <intended-files>
git -C Core commit -m "<message>"
git -C Core push origin main

git -C Modules/Dumplings.Plugins add <intended-files>
git -C Modules/Dumplings.Plugins commit -m "<message>"
git -C Modules/Dumplings.Plugins push origin main
```

Respect the repository's configured Git identity and GPG signing settings (use `-S` if signing is configured/required, and never add yourself as an author or co-author).

### 3. Update the root repository cleanly

- If the root working tree is clean, update submodule pointers (`git add Core Modules/Dumplings.Plugins`), apply any root changes, refresh `Utilities/Testing/Data/inventory/` via `Get-ComponentInventory.ps1` + `-Check`, commit, and push.
- If the root working tree contains unrelated local modifications, create a clean detached worktree at `origin/main` (e.g., `git worktree add --detach ../Dumplings-release origin/main`), initialize submodules at the pushed commits, apply only the intended root files, regenerate and verify `Get-ComponentInventory.ps1 -Check`, commit on the detached worktree, push `HEAD:refs/heads/main`, and remove the temporary worktree (`git worktree remove ...`).

## Reporting requirements

In the final summary of any framework or plugin change, report:

1. Exact test and verification commands executed (Windows and WSL2 where applicable).
2. Passed, failed, and skipped counts — explicitly separating skipped real-fixture or OS-specific tests.
3. Commit hashes pushed per repository (`Core`, `Modules/Dumplings.Plugins`, root) when releasing.
4. Any remaining validation gaps (such as live API tests or real-fixture suites not run offline).
