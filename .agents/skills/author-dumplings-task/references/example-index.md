# Task example index

Open the named task directly and read its current `Config.yaml` and `Script.ps1`. Reuse the source and parsing shape, but verify every package-specific assumption.

## Installer and source patterns
| Pattern | Primary examples | What to reuse |
| --- | --- | --- |
| HTML installer links | `HP.HPCMSL`, `Amazon.AppStream`, `Argente.Utilities`, `RawTherapee.RawTherapee` | Link filtering, official URL resolution, and unambiguous installer selection. |
| Redirect target contains version | `360.360Ent`, `Xmind.Xmind`, `Anthropic.Claude` | Read the version-bearing hop; `360.360Ent` stops at the first GET redirect. Compare architecture variants where applicable. |
| Feed points to an updater artifact | `appmakes.Typora`, `Vivaldi.Vivaldi` | Derive and verify the corresponding full-installer URL; do not submit the update artifact. |
| Sparkle-style appcast | `AppDynamic.AirServer`, `FlorianHeidenreich.Mp3tag`, `Vivaldi.Vivaldi`, `Readdle.Spark` | AirServer uses request-specific user agents. Mp3tag uses normalized `Items` and `Enclosures`. Vivaldi checks architecture feeds, and Spark separates source and manifest versions. |
| electron-updater feed | `Adobe.WorkfrontProof`, `7pace.Timetracker`, `Unity.UnityHub` | Adobe reads YAML directly, Timetracker uses the converter, and Unity uses the configured source provider and selects by architecture. |
| GitHub latest release (canonical style baselines) | `grapedjuice.ytm-rs`, `jorgeio.flaco` | Single-line `Select-DumplingsAsset` next to `Installer +=`, `InstallerType`/`NestedInstallerType`, `NeedsMetadata` archive inspection, `Test-HasMeaningfulReleaseBody` with `else` warning, explicit `Locale` on `ReleaseNotes`/`ReleaseNotesUrl`, and no extra defensive checks. |
| GitHub latest release (multi-family / target triples) | `qyzhg.Prism`, `1357310795.TboxWebdav`, `7zip.7zip`, `astral-sh.uv` | Tag normalization, exact asset predicates, and architecture mapping. |
| GitHub directory contents | `JurgenRathlev.innounp` | Parse versions from filenames, sort with `[ChunkVersion]`, and pin the selected raw URL to its latest commit SHA. |
| Squirrel `RELEASES` | `Amazon.Chime`, `Amazon.AppStream` | Chime uses the configured provider and AppStream decodes the response in the task. Both exclude deltas and sort by `[ChunkVersion]`. |
| Custom EXE wrapper with nested MSI | `ALTEC.DataPrint`, `Apple.iTunes`, `Maximus5.ConEmu`, `Siemens.JT2Go`, `Foxit.FoxitReader` | Exact 7z payload selection, architecture mapping, raw-section extraction, nested wrapper traversal, MSI/MSP projection, and aggregate MSI parsing. |
| Shared vendor provider | `#Argente` with `Argente.*`; `#JetBrains` with `JetBrains.*` | Three or more consumers of the same source, explicit `DependsOn`, a shared normalized catalog, and variant consistency checks. |
| Browser-only extraction | `BLife.CustomCursor` | Short `Use-PlaywrightPage -Stealth -Headless` lease returning a detached URL. |
| Confluence REST blog posts | `Vivi.Vivi` | Space blog list, version-bounded title match, and notes from `body.view.value`. |
| Installer-set replacement | `Xmind.Xmind` | `WinGetReplaceMode`, conditional ARM64 inclusion, and `RealVersion`. |
| Explicit installer query | `RawTherapee.RawTherapee` | Select an existing installer by a `Query` dictionary when task write fields differ. |
| Versionless URL with checksum header | `Altova.XMLSpy.Professional`, `Alibaba.Taobao`, `Alibaba.QwenWork.CN`, `Bazwise.FolderSizeExplorer` | Last-resort detection using `x-amz-meta-sha256`, `Content-MD5`, `x-oss-hash-crc64ecma`, or `x-goog-hash`. |
| Versionless URL with ETag | `ABC.PowerExtension`, `Cjwdev.ADAccountResetTool`, `Amazon.EC2Launch` | Shared tracking and cached file reuse in the first two. EC2Launch keeps its custom mutable-to-versioned URL transition. |
| Versionless URL with Last-Modified | `AnyDesk.AnyDesk`, `Untis.Untis.2026` | Shared tracking, regressed-date verification, and per-architecture validators. Process Lasso now uses its official JSON feed. |
| Versionless URL with Content-Length | `Ardisk.Ardisk` | Weakest last-resort prefilter followed by a content download and SHA256 comparison. |

## Release metadata patterns
| Pattern | Primary examples | What to reuse |
| --- | --- | --- |
| Metadata and installer evidence from separate sources | `ADInstruments.LabChart.DeviceEnabler.BloodFlowMeter` | Release date first, uncaught MSI download and `RealVersion`, then the declared provider's deferred notes lookup. |
| Stable changelog fallback | `Anthropic.ClaudeCode` | Assign the general changelog URL first, parse the raw changelog when the GitHub release body is unsuitable, and replace the URL with a version anchor when found. |
| HTML release-note nodes | `1MHz.Knotes`, `HP.HPCMSL`, `Amazon.AppStream`, `RawTherapee.RawTherapee` | Nested node selection, version boundaries, XPath selection, `Get-TextContent`, and `Format-Text`. |
| Markdown converted to PowerHTML | `9001.copyparty`, `7zip.7zip`, `Anthropic.ClaudeCode` | Markdig extensions, title-node selection, bounded sibling ranges, and direct following-sibling XPath. |
| GitHub release body | `qyzhg.Prism`, `1357310795.TboxWebdav`, `7zip.7zip` | Prism and TboxWebdav register the release for `GitHubReleaseBody` Ice. 7-Zip selects an exact release section in the task. |
| Release-body section filtering | `zhangzejing.ThinkReader`, `AnywhereLabs.DSHDesktop`, `ayangweb.BongoCat` | Persistent `$Skip` state for download or verification sections, standalone SHA-256 table exclusion, and separate locale boundaries. |
| Sparkle metadata | `#Clockify.Clockify`, `#TablePlus.TablePlus`, `Amazon.WorkspacesClient`, `FlorianHeidenreich.Mp3tag` | Raw appcast metadata for direct XML callers, or normalized publication fields for the Mp3tag provider. |
| Line-oriented release notes | `Cjwdev.ADAccountResetTool/Ice.ps1`, `FlorianHeidenreich.Mp3tag`, `Bazwise.FolderSizeExplorer` | A deferred stream reader, a reader over decoded page text, and a reader for an extracted file. |

Retain the [required versus optional failure boundary](release/workflow.md#failure-boundary-and-ordering) and [field-clearing rules](release/workflow.md#clear-stale-release-fields) when reusing an older task example.
