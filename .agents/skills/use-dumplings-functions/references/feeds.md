# Update-feed conversion functions

## Update feed conversion

For a plain public feed, use a selected task source provider when its contract fits. Provider IDs are `squirrel-releases` (`Source.SquirrelReleases`), `electron-builder` (`Source.ElectronBuilder`), `sparkle-appcast` (`Source.Sparkle`), and `tauri-updater` (`Source.TauriUpdater`). Their startup hooks register HTTP clients with the runner's resource scope; tasks receive feed data and do not dispose the clients. The converters below take text already fetched by the caller. See [task feed recipes](../../author-dumplings-task/references/sources/update-feeds.md) for configuration and installer selection.

### `ConvertFrom-SquirrelReleases`

- **Owner:** `Plugins/Source.SquirrelReleases/Libraries/ConvertFrom-SquirrelReleases.ps1` (`Source.SquirrelReleases`, `Activation = 'Lazy'`). Task scripts calling `ConvertFrom-SquirrelReleases` directly must declare `Import-DumplingsPlugin 'Source.SquirrelReleases'` first (verified by `Test-TaskScriptLazyImports.ps1` and CI).
- **Schema:** `ConvertFrom-SquirrelReleases [-Content] <string>`.
- **Pipeline:** Accepts feed text by value or property name.
- **Returns:** Pipeline records with `Version`, `Sha1`, `Filename`, `Filesize`, `IsDelta`, `BaseUrl`, `Query`, and `StagingPercentage`. Absolute HTTP(S) entries split into base URL, leaf filename, and query; a staged rollout percentage is a fraction, so 25% becomes 0.25.
- **Use:** Parse an already retrieved Squirrel `RELEASES` feed.
- **Example:**

```powershell
Import-DumplingsPlugin 'Source.SquirrelReleases'
$Releases = @($FeedText | ConvertFrom-SquirrelReleases)
```

- **Notes:** Does not resolve relative URLs, select a full package, or download anything. Keep any query string when reconstructing a feed URL.

### `ConvertFrom-ElectronBuilderUpdateFeed`

- **Owner:** `Plugins/Content.ElectronBuilderFeed/Libraries/Data/ElectronBuilderFeed.psm1`.
- **Schema:** `ConvertFrom-ElectronBuilderUpdateFeed [-Content] <string>`.
- **Pipeline:** Accepts feed text by value or property name.
- **Returns:** An object with `Version`, `Path`, `Sha512`, `Files`, `ReleaseDate`, and `StagingPercentage`. Each file carries `Url`, `Sha512`, `Size`, and `BlockMapSize` in feed order. URLs are left as authored.
- **Use:** Parse an already retrieved electron-updater `latest.yml` feed.
- **Example:**

```powershell
$Feed = $FeedText | ConvertFrom-ElectronBuilderUpdateFeed
```

- **Notes:** Requires `ConvertFrom-Yaml` from powershell-yaml. `ConvertFrom-ElectronBuilderLatestYaml` is an exported compatibility wrapper with the same input and output. Neither command retrieves or validates installer files.
