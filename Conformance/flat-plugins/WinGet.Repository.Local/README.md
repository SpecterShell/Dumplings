# Local WinGet manifest repository

Stage `WinGet.Repository.Local` to open a trusted local `manifests` directory. The owner depends on `WinGet.Repository`, but the read-only provider does not need GitHub access or submission. Importing the stage exposes a definition factory without opening a repository. Set `RootPath` to the absolute manifests directory when creating the definition or in the preset's `Config` map.

| Contract | Name |
| --- | --- |
| Owner and default catalog ID | `WinGet.Repository.Local` |
| Provided capability | `winget.manifest-repository` |
| Definition factory | `New-WinGetLocalManifestRepositoryDefinition` |

The injected repository offers `GetVersions(packageIdentifier)`, which returns version strings in ascending WinGet order or an empty array for an unknown package, and `ReadManifests(packageIdentifier, packageVersion)`. The latter returns the existing `Version`, `Installer` and `Locale` manifest text set for `ConvertFrom-WinGetManifestYaml`. Requested documents that do not exist are errors. Providers can implement the same two operations without using local files. Consumers that need the WinGet model should also stage `WinGet.Manifest`.

For example, a trusted `ManifestReader` catalog definition can declare `Requires = @{ 'winget.manifest-repository' = $null }`. The preset names the configured provider instance:

```yaml
Version: 1
Instances:
  disk:
    Plugin: WinGet.Repository.Local
    Config:
      RootPath: 'C:\repo\winget-pkgs\manifests'
  reader:
    Plugin: ManifestReader
    Bind:
      winget.manifest-repository: disk
```

Use `Read-DumplingsPluginPreset` to prepare definitions, then pass them to `Start-DumplingsPluginRuntime`. A patch can change `reader.Bind.winget.manifest-repository` to another configured instance. The local reader borrows its directory, closes reads before returning, and rejects new operations after runtime disposal or activation rollback. Use it in the runspace that activated it. It is not a filesystem sandbox or a frozen repository snapshot.

The [offline conformance suite](../WinGet.Repository.LocalStage.Tests.ps1) includes Core and loads its preset reader from the relocated store with `Import-Plugins.ps1 -Runtime`. The base YAML selects `1.10.0` from disk. Its patch binds the same consumer to an in-memory backend that returns `1.9.0` and a different installer URL. The suite also checks literal paths, unchanged source files, disposal and rollback.
