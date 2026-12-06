# Zero Install internals

This reference describes Zero Install Windows bootstrapper, feed, integration, and offline implementation structures consumed by Dumplings. Use the [Zero Install workflow](../../families/zero-install/workflow.md) for package analysis and WinGet authoring.

Read [binary notation](../../parser-development/binary-notation.md), [parser contracts](../../parser-development/contracts.md), and [performance guidance](../../parser-development/performance.md) before changing the parser.

## Supported formats and variants

### Structural routes

| Route | Configuration source | Target identity |
| --- | --- | --- |
| historical generic bootstrapper | CLR type identity, no customizable resource | none |
| fixed-line application bootstrapper | generation-specific embedded text plus optional historical appSettings | embedded `app_uri` when configured |
| INI application bootstrapper | embedded INI replaced by adjacent basename INI when present | active INI `app_uri` |
| content-assisted bootstrapper | any configured route plus embedded or explicit content directory | same target identity; local retrieval inputs remain separate |

### Architecture

#### Components

Zero Install on Windows separates the application bootstrapper from the deployment runtime and signed feed model.

```text
application bootstrapper
+-- managed PE host
+-- embedded or adjacent bootstrap configuration
+-- optional splash and content resources
`-- launch/integration arguments
          |
          v
Zero Install runtime
+-- feed retrieval and signature/trust policy
+-- implementation solver
+-- store and cache
+-- recipe execution
+-- desktop integration
`-- application command execution
```

The bootstrapper can be generic or bound to one feed. It does not contain the complete target package model unless the caller supplies the feed XML. A feed can describe many implementations, architectures, dependencies, commands, entry points, capabilities, retrieval methods, and policy constraints. Parsing those records is not equivalent to solving them.

#### Evidence layers

| Layer | Establishes | Does not establish |
| --- | --- | --- |
| CLR type identity | Zero Install bootstrapper family and historical generic route | target application identity |
| configuration resource or sidecar | feed URI, app name, mode, integration arguments, store options | feed metadata or selected implementation |
| caller-supplied feed XML | package metadata, implementations, dependencies, commands, capabilities, recipes | trust decision or final solver choice |
| embedded/content directory | local feed, icon, stub, key, or implementation archive inputs | acceptance, selection, or complete manifest integrity |
| installed runtime state | store base, trusted keys, cached implementations, preferences | facts recoverable safely from one installer file |

#### Identity domains

The bootstrapper PE version identifies the Zero Install runtime release. The target package identity is the canonical absolute feed URI. Desktop integration transforms that URI with `FeedUri.PrettyEscape` to form the uninstall key. Implementation IDs and manifest digests identify one implementation tree and must not be used as ProductCode.

`DisplayVersion` remains empty for the built-in desktop-integration ARP row because Zero Install deliberately removes or omits that value. Feed implementation versions are solver candidates; they are not ARP DisplayVersion.

#### Configuration precedence

Configuration storage changed independently from runtime behavior. The active configuration can come from a CLR resource, adjacent executable INI, or historical `EXE.config` appSettings. The parser applies source-backed precedence and retains the embedded configuration separately when a sidecar wins.

#### Trust boundary

The parser can read bootstrap resources, decode caller-supplied feed XML without DTDs, enumerate recipes, and materialize one explicitly selected implementation from caller-supplied local artifacts. It does not retrieve feeds or artifacts, verify OpenPGP trust, select a stability policy, resolve distribution packages, run the solver, execute commands, or publish an unverified implementation tree.

### Format history

#### Configuration profiles

`ZeroInstallFormatCatalog.psd1` separates storage profiles from feature introduction versions.

| Profile | Observed releases | Storage |
| --- | --- | --- |
| `LegacyGenericBootstrapper` | 2.11.0 through 2.11.5 | source-backed CLR type identity, no customizable configuration resource |
| `EmbeddedConfig3Mode` | 2.11.6 through 2.20 | fixed UTF-8 lines for URI, name, and mode |
| `EmbeddedConfig5Mode` | 2.21 | fixed lines with additional integration fields |
| `EmbeddedConfig5Integrate` | 2.22 | fixed lines with separate application and integration arguments |
| `EmbeddedConfig6AppFingerprint` | 2.23.0 | six fixed lines with self-update URI and application fingerprint |
| `EmbeddedConfig6KeyFingerprint` | 2.23.1 through 2.24.0 | six fixed lines with self-update URI and key fingerprint |
| `EmbeddedConfig7` | 2.24.1 through 2.24.7 | seven fixed lines adding customizable store-path policy |
| `ConfigIni` | 2.24.8 through 2.25.2 | `ZeroInstall.config.ini` |
| `BootstrapConfigIni` | 2.25.3 and later | `ZeroInstall.BootstrapConfig.ini` plus adjacent basename INI override |

Exact profile names are executable parser data. Use the catalog to determine them. Do not infer them from line count in documentation.

#### Sidecar precedence

```text
2.11.6-2.11.7: embedded fixed lines
2.11.8-2.24.7: embedded fixed lines -> qualifying appSettings in EXE.config
2.24.8-current: embedded INI -> adjacent EXE-basename.ini replacement
```

#### Runtime behavior boundaries

| Version | Behavior introduced or removed |
| --- | --- |
| 2.11.0 | generic deployment `--silent` and `--verysilent` |
| 2.11.6 | customizable bootstrap config and `--content-dir` |
| 2.11.8 | adjacent appSettings overrides |
| 2.14.5 | legacy generic deployment silent aliases removed |
| 2.21.0 | desktop-integration ARP entry |
| 2.23.0 | app-bootstrapper `--silent`; GUI retains progress |
| 2.23.1 | `--machine` and `--no-integrate` |
| 2.23.3 | ARP display-name suffix removed |
| 2.23.9 | `--prepare-offline` |
| 2.24.0 | ARP Publisher, `--refresh`, GUI `--background`, and GUI `--verysilent` |
| 2.24.6 | embedded content and split target/runtime version options |
| 2.24.7 | `--wait` |
| 2.24.8 | INI configuration, `--store-path`, and `--integrate-args` |
| 2.25.3 | current embedded INI resource name |
| 2.25.4 | `estimated_required_space` |
| 2.25.12 | ARP modify command and `NoModify=0` |
| 2.27.5 | target `--feed` separated from runtime `--0install-feed` |

When PE version is absent, a profile proves a feature only if its complete version interval lies on one side of the boundary. Otherwise the feature remains unresolved.

## Binary structure

[Container layouts and record framing](binary-format.md#binary-structure).

## Detection invariants

[Structural detection rules](parser-implementation.md#detection).

## Metadata projection

[Field sources and runtime evidence](metadata-model.md#metadata-projection).

## Bounds and malformed input

[Validation and extraction limits](parser-implementation.md#limits-and-gaps).

## Performance considerations

[Operation reuse and performance notes](parser-implementation.md#performance-considerations).

## Known gaps

[Known gaps and unresolved behavior](parser-implementation.md#limits-and-gaps).

## Implementation mapping

[Plugin files and implementation entry points](parser-implementation.md#zero-install-parser-implementation).

## Representative fixtures

[Fixture coverage and regression evidence](parser-implementation.md#coverage).

## Source references

- [0install/0install-win](https://github.com/0install/0install-win)
- [0install/0install-dotnet](https://github.com/0install/0install-dotnet)
- [Zero Install feed specification](https://docs.0install.net/specifications/feed/)
- [Zero Install on Windows](https://docs.0install.net/details/windows/)
- [nano-byte/common](https://github.com/nano-byte/common)
