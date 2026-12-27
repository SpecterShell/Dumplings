---
name: use-dumplings-functions
description: Select and use shared Dumplings plugin, Core, PowerHTML, and powershell-yaml functions for networking, redirects, response decoding, temporary files, archive extraction, text and structured data, time conversion, update feeds, Playwright browser access, HTML parsing, and YAML processing. Use alongside installer analysis, WinGet manifest authoring, or Dumplings task authoring whenever commands or scripts need project helper APIs.
---

# Use Dumplings functions

## Execution context

Use PowerShell 7.6 LTS (`pwsh`). Core loads Eager command modules before invoking a task; tasks calling commands owned by `Activation = 'Lazy'` plugins (such as `Installer.*`, `Task.InstallerCommands`, `Browser.Playwright`, `Provider.Tauri`, or `Data.ProtocolBuffers`) must explicitly call `Import-DumplingsPlugin '<PluginId>'` first (enforced by `Utilities/Testing/Test-TaskScriptLazyImports.ps1` and CI). For checkout commands, standalone imports, store registration, or owner settings, follow [Load Dumplings plugins](references/plugin-loading.md). Registering a store does not activate all its plugins.

After loading the selection, use `Get-Command <Name> -Syntax` to check parameters against an older example. Reuse commands from their owning plugins; do not copy their implementations.

Verify a changed selection in a fresh PowerShell session. Runtime disposal restores configured settings and releases owned resources, but does not unload command modules. Use the [`Data.Conversion` commands](../../../Modules/Dumplings.Plugins/Plugins/Data.Conversion/README.md) for detached data copies and structural comparison. Do not clone disposable resources or treat a copied scriptblock as safe to invoke across runspaces.

## Function groups

- Read [networking](references/networking.md) for GitHub API calls, URI composition, redirects, headers, response decoding, and embedded JSON.
- Read [files and archives](references/files.md) for cached downloads, temporary paths, and bounded archive extraction.
- Read [content and data](references/content-data.md) for text normalization, HTML text projection, encodings, INI/XML conversion, lists, and time conversion.
- Read [update feeds](references/feeds.md) for Squirrel and electron-builder feed strings already retrieved by the caller.
- Read [browser access](references/browser.md) for scoped Playwright leases and detached browser results.
- Read [external modules](references/external-modules.md) for PowerHTML and powershell-yaml commands.

Read only the groups needed for the current operation. Use `$analyze-winget-installer` for family-specific parser APIs, `$author-winget-manifest` for manifest fields, and `$author-dumplings-task` for task lifecycle and source recipes.

Owner paths in these references are relative to `Modules/Dumplings.Plugins`.

## Usage rules

Reuse shared helpers and follow their ownership and cleanup contracts. Package-task contexts can retain submitted installer downloads in `$Context.InstallerFiles`; see [files and archives](references/files.md) for cache ownership. Standalone callers own temporary resources unless the function states otherwise.

For versionless sources, use `Get-DumplingsTaskUpdate -InstallerTracking` and `Complete-DumplingsTaskUpdate`. Read the [versionless task contract](../author-dumplings-task/references/sources/versionless.md) for validators, per-entry overrides, callback ownership, and legacy-state mappings.

Keep browser leases short and return detached values. Never retain page, locator, response, or browser objects after a scoped helper returns. Never execute a downloaded installer on the host.
