# PowerShell conventions

## Runtime target

- Target **PowerShell 7.6 LTS** (`.NET 10`) across `Core/`, `Modules/Dumplings.Plugins/`, and `Utilities/Testing/`.
- Start entrypoint scripts, test suites, and standalone tools with `#Requires -Version 7.6`.
- Do not introduce PowerShell 7.4 or `.NET 8` fallback branches.

## File encoding, line endings, and formatting

- **UTF-8 without BOM** for every `.ps1`, `.psm1`, `.psd1`, `.cs`, `.yaml`, `.json`, and `.md` file. Watch out for editors or PowerShell cmdlets silently writing a UTF-8 BOM on files containing non-ASCII characters; use `[Text.UTF8Encoding]::new($false)` when writing files programmatically.
- **CRLF (`\r\n`)** line endings with a **final trailing CRLF** and **no trailing whitespace**.
- **OTBS formatting**: Format `.ps1` and `.psm1` files with two-space indentation and One True Brace Style (`} else {`, `} catch {`) via [OTBS.psd1](../../../../Utilities/Testing/OTBS.psd1):

```powershell
Invoke-Formatter -Settings .\Utilities\Testing\OTBS.psd1 -ScriptDefinition (Get-Content -LiteralPath <path> -Raw)
```

- **Static analysis**: Run `Invoke-ScriptAnalyzer` with [PSScriptAnalyzerSettings.psd1](../../../../Utilities/Testing/PSScriptAnalyzerSettings.psd1). Never suppress warnings with ad-hoc inline attributes when a clean code fix exists.
- **Bulk `.psd1` edits**: Format on a candidate copy in `pwsh -NoProfile`, compare AST, non-layout tokens/comments, imported values, and key order, and verify import in a fresh process before replacing the original.

## PowerShell idioms and Dumplings pitfalls

- **`Set-StrictMode -Version 3`**: Scripts and tests assume strict mode. Check dictionary membership (`Contains` / `ContainsKey`) before indexing, check property existence (`PSObject.Properties.Match(...)`) on dynamic objects, and initialize variables before conditional branches.
- **Direct interface-cast dictionary dispatch**: When a helper accepts both `Hashtable`/`OrderedDictionary` and generic `Dictionary[string, object]`, invoke interface methods via a direct inline cast:

```powershell
# Good: works for Hashtable, OrderedDictionary, and Dictionary[string, object]
if (([Collections.IDictionary]$Map).Contains($Key)) { ... }

# Avoid: assigning to a variable can lose explicit interface dispatch on generic dictionaries
```

- **Unary comma returns**: PowerShell unrolls enumerables emitted to the pipeline. Whenever a function or `Bail`/`Waterfall` hook handler must return a single array or list (including 0- or 1-element arrays), use `return , $Value` (or `Write-Output -NoEnumerate`).
- **Native command errors**: Checking `$LASTEXITCODE` explicitly or setting `$PSNativeCommandUseErrorActionPreference = $true` inside the calling scope is required for native binaries like `git`; PowerShell does not automatically throw on non-zero exit codes otherwise.
- **No module-wide `$ErrorActionPreference`**: Keep `$ErrorActionPreference` scoped inside functions or pass `-ErrorAction Stop` per call in `.psm1` modules (enforced by `Test-RepositoryGovernance.Tests.ps1`).
- **Keep pipeline streams clean**: Suppress unwanted return values (`$null = $List.Add(...)`, `[void]...`) inside functions, `Runtime.ps1`, and hook callbacks so stray values never leak into returned data or trigger false `Bail` stops.

## Pester testing conventions

- Import Pester `>= 6.2.0` (matches `Invoke-Regression.ps1`).
- **Target the owning module with `Mock -ModuleName`**: When mocking an internal or module-scoped command, always pass `-ModuleName <OwningModuleName>` so the mock binds inside the module under test rather than the test script scope.
- **Tagging**:
  - Tag pure offline unit suites `-Tag Unit` so `Invoke-Regression.ps1 -Component Plugins -Offline` runs them.
  - Tag real downloaded-media suites `-Tag RealFixture` and live network tests `-Tag Live` so offline CI excludes them cleanly.
- **Isolation**: Build synthetic workspaces and temporary files inside Pester's `$TestDrive`. Never depend on host `Tasks/`, live credentials, or executing installers.

## Cold-safe tab completion

Use [Completion.psm1](../../../../Core/Libraries/Completion.psm1) (`Register-DumplingsArgumentCompleter`) for CLI parameters across `Core/`, `Utilities/Testing/`, and user-facing plugin commands. Completers must stay cold-safe: inspect filesystem paths or static tables directly without importing heavy modules, invoking network requests, or throwing on missing paths.

## Markdown documentation hygiene

Run [Test-DocumentationHygiene.ps1](../../../../Utilities/Testing/Test-DocumentationHygiene.ps1) on every created or edited `.md` file:

```powershell
.\Utilities\Testing\Test-DocumentationHygiene.ps1 -Path <file-or-dir>
```

It enforces UTF-8 without BOM, CRLF line endings, final CRLF newline, no trailing whitespace, balanced fenced code blocks, valid local relative links, and bans AI-cliché phrasing.
