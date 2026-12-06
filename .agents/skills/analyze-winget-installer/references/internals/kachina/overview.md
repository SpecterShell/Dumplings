# Kachina internals

This reference describes the Kachina installer structures and runtime behavior consumed by Dumplings. Use the [Kachina workflow](../../families/kachina/workflow.md) for package analysis and WinGet authoring.

The upstream Kachina repository had no declared license when this implementation was written. These pages record independently observed structures and source-backed behavior. The Dumplings parser is independently implemented under Apache-2.0.

## Supported formats and variants

### Structural routes

| Route | Record order | Intended use |
| --- | --- | --- |
| `LegacyScan` | `.config.json`, optional `.image`, `.metadata.json`, payload records | early sequential `!INS` media |
| `EarlyIndexed` | `\0INDEX` before `\0CONFIG` and metadata | first indexed generation with original pre-index ordering |
| `Indexed` | `\0CONFIG`, optional image, `\0INDEX`, `\0META`, payloads | current embedded media |
| `ConfigOnly` | configuration and optional image, no metadata or payload | online installer or updater |

### Architecture

#### Producer and host

Kachina packs one application release into a Windows PE. Tagged releases through 0.5.1 use a Tauri host with a web UI. The later `refactor/native` branch replaces that host with native Win32 and WebView2 code while preserving the pre-index, TLV, metadata, index, and per-file Zstandard container. Host generation and container generation are independent evidence.

The builder starts from a host executable, patches the DOS-area pre-index when that generation uses one, and appends configuration, image, index, metadata, payload, patch, and optional prerequisite records. Installed updater and uninstaller files are reconstructed from the executable prefix and are never stored as ordinary payload records.

#### Evidence layers

| Layer | Establishes | Does not establish |
| --- | --- | --- |
| PE host | native architecture, requested execution context, reconstruction prefix | payload architecture or exact builder release |
| DOS pre-index | record start and declared control-record lengths | sequential record validity by itself |
| TLV sequence | physical records, offsets, lengths, control JSON, payload bytes | installed paths without metadata |
| compact index | expected record boundaries | records appended after the indexed set |
| configuration JSON | identity, path defaults, UAC strategy, runtime packages, updater/uninstaller names | release version |
| metadata JSON | version, installed paths, sizes, hashes, patches, deletions | final target-machine state |
| runtime state | selected source, target directory writability, elevation, current version | facts unavailable to static parsing |

#### Identity domains

`regName` is the built-in uninstall key name and therefore the ProductCode evidence. `appName` supplies the ARP display name. `tag_name` in release metadata supplies DisplayVersion. Payload record names are content hashes and do not identify installed paths. One hash can back several metadata paths.

The PE version resource can belong to the host or packaged release. It is not used as the format generation. `FormatGeneration` comes from the control-record order and pre-index state.

#### Installation paths and scope

The default target is Program Files plus `programFilesPath`, which requires elevation and writes HKLM ARP state. `uacStrategy` controls whether another `-D` target can remain unelevated:

| Strategy | Private target | Writable shared target | Unwritable target |
| --- | --- | --- | --- |
| `force` | elevate | elevate | elevate |
| `prefer-admin` | stay unelevated | elevate | elevate |
| `prefer-user` | stay unelevated | stay unelevated | elevate |

The runtime chooses HKLM when elevated and HKCU otherwise. The parser reports the default machine route and complete supported-scope alternatives. It does not infer user scope merely because the host process used for analysis is unelevated.

#### Trust boundary

The repository source had no declared license when the parser was implemented. The Apache-2.0 parser is independently written from format and behavior observations. It may parse JSON, validate hashes, decompress Zstandard records, reconstruct host prefixes, and inspect extracted PE files. It does not execute the installer, fetch online metadata, run prerequisites, apply HDiff patches, or infer dynamic target-directory state.

### Format history

Kachina release numbers are not stored as an authoritative builder version in the container. The parser reports structural generations and a source-backed compatibility range.

| Structural generation | Known release boundary | Control-record order | Index state |
| --- | --- | --- | --- |
| `LegacyScan` | 0.0.1 through 0.0.17 | `.config.json`, optional `.image`, `.metadata.json`, payloads | no compact index or pre-index routing |
| `EarlyIndexed` | 0.0.18 | `\0INDEX`, `\0CONFIG`, optional `\0IMAGE`, `\0META` | original pre-index order. The first field can include the historical INDEX-header double count |
| `Indexed` | 0.0.19 and later embedded media | `\0CONFIG`, optional `\0IMAGE`, `\0INDEX`, `\0META` | corrected order and validated boundaries |
| `ConfigOnly` | observed from 0.0.25 | `\0CONFIG`, optional image; metadata and payload absent | five pre-index lengths are zero and target data comes from the configured source |

#### Host transitions

The tagged Tauri releases and the later native branch can both use `Indexed` or `ConfigOnly` media. The host rewrite does not define a new payload format. Detection must therefore use structured TLV and JSON evidence and ignore Tauri strings, WebView2 imports, or UI resources.

#### Metadata hash transitions

Legacy metadata uses `md5` record identities. Current metadata can use `xxh`, interpreted as XXH3-128 according to the builder/runtime source and fixture verification. The parser chooses the field present on each metadata item and verifies decompressed bytes with that algorithm. An unknown hash label remains unsupported. It is not guessed from its width.

#### Index compatibility

The compact index is advisory cross-check evidence. Sequential TLV parsing is authoritative because runtime packages may be appended after the indexed records. Every indexed tuple must resolve to an actual sequential TLV boundary. A malformed index does not authorize seeking to arbitrary file ranges.

#### Runtime feature stability

The proven `-S`, `-I`, `-D`, `-O`, and `-U` command-line forms span the supported generated media. Configuration source catalogs, runtime package arrays, mirror/update fields, and metadata deletion lists were added over time but remain ordinary JSON fields. Unknown fields are preserved in `Configuration` or `Metadata` and do not change parser routes.

## Binary structure

[Container layouts and record framing](binary-format.md#binary-structure).

## Detection invariants

[Structural detection rules](parser-implementation.md#detection).

## Metadata projection

[Field sources and runtime evidence](metadata-model.md#metadata-projection).

## Bounds and malformed input

[Validation and extraction limits](parser-implementation.md#safety-limits).

## Performance considerations

[Operation reuse and performance notes](parser-implementation.md#performance-considerations).

## Known gaps

[Known gaps and unresolved behavior](parser-implementation.md#limits-and-gaps).

## Implementation mapping

[Plugin files and implementation entry points](parser-implementation.md#kachina-parser-implementation).

## Representative fixtures

[Fixture coverage and regression evidence](parser-implementation.md#coverage).

## Source references

- [Kachina repository](https://github.com/YuehaiTeam/kachina-installer)
- [Kachina configuration example](https://github.com/YuehaiTeam/kachina-installer/blob/main/README.md)
- [Kachina builder](https://github.com/YuehaiTeam/kachina-installer/tree/main/src-tauri/src/builder)
- [Kachina argument parser](https://github.com/YuehaiTeam/kachina-installer/blob/main/src-tauri/src/cli/arg.rs)
- [Kachina registry implementation](https://github.com/YuehaiTeam/kachina-installer/blob/main/src-tauri/src/installer/registry.rs)
- [Kachina update and finalization flow](https://github.com/YuehaiTeam/kachina-installer/blob/main/src/App.vue)
