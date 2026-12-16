# Local WinGet manifest repository

Stage `WinGet.Repository.Local` to open a trusted local repository working tree. The owner depends on `WinGet.Repository`, and the read-only provider does not need GitHub access or submission. Importing the stage exposes `New-WinGetLocalRepositoryDefinition` without opening a repository. Configure `Path` and `ManifestPath` (empty string for repository root) when creating the definition or in the preset's `Config` map.

| Contract | Name |
| --- | --- |
| Owner and default catalog ID | `WinGet.Repository.Local` |
| Provided capability | `winget.repository.read` |
| Definition factory | `New-WinGetLocalRepositoryDefinition` |

The injected repository offers `GetVersions(packageIdentifier)`, returning a typed result (`Status`, `Versions`, `Snapshot`), and `ReadManifests(packageIdentifier, packageVersion, snapshot)`, returning `Status`, `Documents` (`Version`, `Installer`, `Locale`), and `Provenance`. Consumers that need the WinGet model should also stage `WinGet.Manifest`.

For example, a trusted `ManifestReader` catalog definition can declare `Requires = @{ 'winget.repository.read' = $null }`. The preset names the configured provider instance:

```yaml
- id: disk
  name: WinGet.Repository.Local
  config:
    Path: 'C:\repo\winget-pkgs'
    ManifestPath: manifests
- id: reader
  name: ManifestReader
  bind:
    winget.repository.read: disk
```

Use `Read-DumplingsPluginPreset` to prepare definitions, then pass them to `Start-DumplingsPluginRuntime`. A patch can rebind `reader`'s `winget.repository.read` requirement to another configured instance. The local reader borrows its directory, closes reads before returning, and rejects new operations after runtime disposal or activation rollback.

The [offline conformance suite](../WinGet.Repository.LocalStage.Tests.ps1) includes Core and loads its preset reader from the relocated store with `Import-Plugins.ps1 -Runtime`. The base YAML selects `1.10.0` from disk. Its patch binds the same consumer to an in-memory backend that returns `1.9.0` and a different installer URL. The suite also checks literal paths, unchanged source files, disposal, rollback, and relative `Path` resolution.
