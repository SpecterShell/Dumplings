# Installer update feeds

See the [task example index](../example-index.md) for current implementations of these patterns.

Before choosing an electron-updater or tauri-updater feed, apply [GitHub release source priority](selection.md#github-release-source-priority). Use the matching GitHub releases when they deliver the official installers, and warn the user if the application's effective updater points elsewhere.

## Sparkle appcasts

For a supported public appcast, select `Source.Sparkle` in the preset and set `Source.Provider: sparkle-appcast` with `Source.Options.Uri` in the task config. The [reader](../../../../../Modules/Dumplings.Plugins/Plugins/Source.Sparkle/README.md) returns normalized `Items` and `Enclosures`. It preserves feed order and relative URLs. Use the actual channel and architecture predicates to select a full installer.

For example, when the observed stable item has exactly one full Windows enclosure:

```powershell
$Item = (Invoke-DumplingsTaskSource).Items | Where-Object { $_.Categories -contains 'appcast' } | Select-Object -First 1
$Enclosures = @($Item.Enclosures | Where-Object { $_.Url -and $_.Version -and -not $_.DeltaFrom })
if ($Enclosures.Count -ne 1) { throw 'Expected one stable Windows enclosure.' }

$Context.CurrentState.Version = $Enclosures[0].Version
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri $Context.Config.Source.Options.Uri $Enclosures[0].Url
}
```

The category and one-enclosure assumption are source-specific; do not treat them as a general Windows filter. For a feed with custom headers or fields the provider does not expose, parse the direct response, as `AppDynamic.AirServer` does. PowerShell may emit a recognized RSS or Atom feed's elements directly without wrapping them in the root. Inspect the actual shape before selecting entries.

- `AppDynamic.AirServer` reads separate x86 and x64 feeds, verifies equal versions, and records each enclosure's nested installation file.
- `FlorianHeidenreich.Mp3tag` selects the `appcast` category on normalized `Items` and derives x86 from the x64 enclosure URL.
- `Vivaldi.Vivaldi` verifies x86, x64, and ARM64 feeds and changes the auto-update URL to the corresponding stable full installer.
- `Readdle.Spark` separates the feed version used for state comparison from the shorter manifest version through `RealVersion`.

Keep optional dates and notes in [metadata enrichment](../release/feeds-text.md#sparkle-release-metadata), using the fields from the selected item.

## electron-updater feeds

For a supported public feed, select `Source.ElectronBuilder` and set `Source.Provider: electron-builder` with `Source.Options.Uri` in the task config. Call `$Feed = Invoke-DumplingsTaskSource`. `Unity.UnityHub` is a current provider example. The [Adobe provider replay](../../../../../Conformance/task-migrations/ordinary-samples/adobe-feed/) is a separate fixture and differs from Adobe's production task.

If the endpoint needs specific headers or decoding, retrieve the text in the task. Prefer the [dedicated converter](../../../use-dumplings-functions/references/feeds.md#convertfrom-electronbuilderupdatefeed) used by `7pace.Timetracker` over the raw YAML approach in `Adobe.WorkfrontProof`:

```powershell
$Prefix = 'https://publisher.example/releases/'
$Feed = Invoke-WebRequest -Uri "${Prefix}latest.yml" | Read-ResponseContent | ConvertFrom-ElectronBuilderUpdateFeed
if (@($Feed.Files).Count -ne 1) { throw 'Expected exactly one installer in the selected feed.' }

$Context.CurrentState.Version = $Feed.Version
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Feed.Files[0].Url
}
```

For a feed with more than one file, filter by evidence such as architecture as `Unity.UnityHub` does. Verify the selected files match the intended version and are full installers. Use an optional feed `ReleaseDate` only in the metadata branch after the check, and leave it out of required version discovery.

Some applications call electron-updater `setFeedURL()` and leave an invalid `app-update.yml`. Discover and verify the effective official feed before writing the task. If static configuration is insufficient, follow [VM update-source discovery](../../../analyze-winget-installer/references/workflows/vm-network-capture.md#discover-the-update-source). Fetch the feed in the task. Converters do not access the network.

## Tauri updater feeds

For a public static Tauri feed, select `Source.TauriUpdater` and set `Source.Provider: tauri-updater` with `Source.Options.Uri`. Read `(Invoke-DumplingsTaskSource).Platforms`. `ArtifactKind` is only a suffix-based hint and does not prove that an asset is a full Windows installer. Shuitun keeps its ZIP-to-EXE rule in the task. See the [source contract](../../../../../Modules/Dumplings.Plugins/Plugins/Source.TauriUpdater/README.md) before using the platform URL or signature fields.

## Squirrel RELEASES

For a public `RELEASES` feed that needs only an HTTP GET, set `Source.Provider: squirrel-releases` and `Source.Options.Uri` in `Config.yaml`, then call `Invoke-DumplingsTaskSource`. The [provider](../../../../../Modules/Dumplings.Plugins/Plugins/Source.SquirrelReleases/README.md) emits the same records as the text converter. The task still filters out deltas and chooses an actual installer; Amazon Chime uses the package version to build its separate EXE URL.

For direct retrieval as in `Amazon.AppStream`, use [BOM-aware response decoding and feed conversion](../../../use-dumplings-functions/references/feeds.md#convertfrom-squirrelreleases):

```powershell
Import-DumplingsPlugin 'Source.SquirrelReleases'
$Release = Invoke-WebRequest -Uri $ReleasesUrl | Read-ResponseContent | ConvertFrom-SquirrelReleases | Where-Object { -not $_.IsDelta } | Sort-Object -Property { [ChunkVersion]$_.Version } -Bottom 1
```

Both tasks sort the non-delta records by version. Verify the full installer's URL and never treat the record's `.nupkg` as that installer.
