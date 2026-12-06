# Zero Install metadata model

See the [family overview](overview.md) for supported formats and source references.

## Metadata projection

### Bootstrap configuration

The active configuration can supply `app_uri`, application name, launch mode, application arguments, desktop-integration arguments, catalog URI, self-update URI, key fingerprint, content directory, store-path customization, and estimated space. Generic launchers have no `app_uri` and therefore no target ProductCode.

Early `app_mode` can be `run`, `integrate`, or `none`. Later layouts infer integration from non-empty integration arguments. Application arguments and integration arguments remain separate.

### Feed root

The feed parser returns localized name, summary, description, publisher, homepage, replacement metadata, feed references, entry points, implementations, package implementations, requirements, restrictions, bindings, commands, retrieval methods, and capabilities.

Scalar group attributes use nearest-value inheritance. Collection records accumulate from implementation to inner group to outer group in source order. Each projected record retains its declaring level.

### Implementations

An implementation can define ID, version, architecture, stability, rollout percentage, license, main command, self-test, documentation directory, dependencies, commands, bindings, and retrieval methods. A package implementation delegates deployment to a distribution package manager. `ApplicableImplementations` applies only the known Zero Install runtime-version condition. It is not solver output.

### Runtime-version conditions

`if-0install-version` supports exact versions, exclusions, inclusive lower and exclusive upper bounds, open bounds, and union with `|`. Conditions inherit through containing groups. A missing runtime version leaves conditional applicability as null, and the record is neither selected nor rejected.

### Commands and dependencies

Commands preserve path, arguments, `for-each`, working directory, runner, and inherited metadata. Requirements and restrictions preserve interface URI, version constraints, architecture constraints, importance, and bindings. Dynamic feed imports and distribution package resolution remain solver inputs.

### Capabilities

Windows-compatible URL-protocol and file-type capabilities are normalized into available protocols and extensions. Compiled integration arguments determine which categories the bootstrapper requests. When category selection is interactive or unknown, `AvailableProtocols` and `AvailableFileExtensions` remain evidence but `Protocols` and `FileExtensions` stay unresolved.

### URI identity

The canonical absolute feed URI is transformed by `FeedUri.PrettyEscape`: ASCII letters and digits remain unchanged, `/` becomes `#`, and every other UTF-16 code unit becomes `%` plus lowercase hexadecimal. This is not URL encoding. Non-BMP characters produce two escaped surrogate values.

### Retrieval recipes

Recipes preserve ordered archive, file, rename, remove, and copy-from steps. Unknown elements remain in `UnknownSteps` and make complete offline materialization unavailable. The parser does not silently skip an operation that could change the verified tree.

### Setup runtime

#### Generic and application-bound launchers

A generic launcher deploys or starts Zero Install itself and has no target feed identity. An application-bound launcher passes `app_uri`, application arguments, and optional integration arguments to the deployed runtime.

```text
no app_uri
`-- generic runtime launcher or deployment bootstrapper

app_uri + run mode
+-- resolve target feed and implementation
`-- run target without desktop-integration ARP registration

app_uri + integration mode
+-- resolve target feed and implementation
+-- create requested desktop integrations
+-- write target ARP record on supported runtimes
`-- run target unless silent/no-run behavior suppresses launch
```

#### Silent behavior

The old generic deployment bootstrapper used `--verysilent` for silent installation and `--silent` for progress UI. Those aliases disappeared in 2.14.5. Application-bound silent behavior was added later. From 2.23.0, GUI `--silent` keeps progress UI while console `--silent` is fully silent. From 2.24.0, GUI `--verysilent` suppresses progress.

The parser returns modes from both runtime version and bootstrapper type. A current generic `zero-install.exe` without application configuration remains interactive-only for target-package authoring even though the runtime exposes many ordinary command options.

#### Machine scope and store path

Application desktop integration defaults to user scope. `--machine` selects machine integration from 2.23.1. If compiled integration arguments already contain `--machine`, the artifact is fixed to machine scope. Otherwise the same artifact can expose a machine variant.

`--store-path` is available from the INI generation and changes the implementation store. It is an install-location suggestion only when the artifact enables customizable store paths. Runtime `InstallBase`, command stubs, and generated icon paths still depend on deployed state.

#### Integration categories

Integration removes selected categories before adding categories. `--add-all` includes capabilities, menu, desktop, send-to, aliases, auto-start, and default access points. `--add-standard` includes capabilities, menu, send-to, and aliases. Capability registration includes explicit-only capabilities. Default access points exclude them. With no deterministic add/remove category, the runtime opens integration UI and static output cannot claim final associations.

#### Solver and trust

The runtime validates feed signatures and trust, applies stability and rollout preferences, resolves dependencies and architecture, selects retrieval methods, materializes the implementation, and runs a command. The parser intentionally stops before these decisions. Caller-supplied feed XML is metadata evidence; it does not authorize downloading or executing its references.

#### Embedded and offline content

Content resources or a content directory can provide feeds, images, integration stubs, keys, and implementation archives. The runtime imports recognized files before normal network resolution. `Expand-ZeroInstallImplementation` models one explicitly selected retrieval method from caller-supplied local inputs and verifies the resulting manifest digest before publishing files.

#### First run

The target application can create additional ARP values, protocols, extensions, user files, and services after launch. The built-in integration projection does not predict those effects. Capture after-install and after-first-run VM snapshots when target behavior matters.

### Uninstaller and ARP

#### Registration boundary

Application desktop integration begins writing an Apps & Features row in runtime 2.21.0. A bound bootstrapper that only runs the target does not write this row. Generic runtime launchers do not have a target ProductCode.

User integration writes HKCU. Machine integration writes HKLM. The uninstall subkey is the `FeedUri.PrettyEscape` form of the canonical target feed URI.

#### ARP value history

| Value | Behavior |
| --- | --- |
| `DisplayName` | feed name plus ` (Zero Install)` before 2.23.3. Plain feed name afterward |
| `Publisher` | feed publisher from 2.24.0 |
| `URLInfoAbout` | feed homepage |
| `DisplayVersion` | absent or deleted by built-in integration |
| `UninstallString` | deployed `0install-win.exe remove <feed-uri> [--machine]` |
| `QuietUninstallString` | uninstall command plus `--batch --background` |
| `ModifyPath` | deployed `0install-win.exe integrate <feed-uri> [--machine]` from 2.25.12 |
| `NoModify` | 1 before 2.25.12, then 0 |
| `NoRepair` | 1 |

The executable path depends on deployed runtime `InstallBase`. The parser returns executable and argument evidence separately and never manufactures a quoted absolute command.

#### ProductCode rules

`ProductCode` is emitted only when all of these are true:

- The bootstrapper has an absolute target `app_uri`.
- The compiled mode requests desktop integration.
- The runtime generation supports application ARP registration.

When integration or runtime support is absent, `UninstallKeyNameCandidate` can still show the deterministic escaped URI, but it is not promoted to ProductCode.

#### Associations

Desktop integration can register protocols and file types from feed capabilities. Final association evidence also depends on compiled integration categories. The parser returns deterministic selections as `Protocols` and `FileExtensions`, and keeps the complete compatible feed set as available evidence when selection is interactive.

#### Manifest matching

Do not put a feed implementation version into `AppsAndFeaturesEntries.DisplayVersion`. The built-in ARP row does not write one. A target application can later write or modify ARP state, so VM comparison remains necessary when the package has first-run registration behavior.
