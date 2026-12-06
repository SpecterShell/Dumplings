# install4j internals

This directory explains how install4j turns a project, application files, Java launchers, installer actions, and an optional Java runtime into Windows media. It documents the producer and runtime separately from the Dumplings command surface.

Use the [install4j package workflow](../../families/install4j/workflow.md) when the immediate goal is a WinGet manifest. Dumplings-specific format routing is kept in [parser implementation notes](parser-implementation.md), and current support is recorded in [coverage and remaining work](parser-implementation.md#coverage).

## Supported formats and variants

[Architecture and format history](architecture.md#parsing-behavior).

## Binary structure

[Container layouts and record framing](binary-format.md#binary-structure).

## Detection invariants

[Structural detection rules](parser-implementation.md#detection-order).

## Metadata projection

[Field sources and runtime evidence](metadata-model.md#metadata-projection).

## Bounds and malformed input

[Validation and extraction limits](parser-implementation.md#limits-and-gaps).

## Performance considerations

[Operation reuse and performance notes](parser-implementation.md#performance-considerations).

## Known gaps

[Known gaps and unresolved behavior](parser-implementation.md#limits-and-gaps).

## Implementation mapping

`Modules/Dumplings.Plugins/Plugins/Installer.Install4j/Plugin.psd1` loads `Libraries/Installers/Install4j.psm1`. Its adjacent `Install4jFormatCatalog.psd1` defines the launcher, configuration, and payload routes. See the [parser implementation](parser-implementation.md#detection-order) for the distinction between the family probe and strict PE detection.

### Important shipped artifacts

| Artifact | Role |
| --- | --- |
| `*.install4j` | Authoring project XML consumed by the builder. |
| `i4jparams.conf` | Serialized application, launcher, installer, screen, action, variable, and media configuration. |
| `i4jruntime.jar` | Runtime implementation for installer applications and standard actions. |
| `user.jar` and extension JARs | Compiled project code and custom extensions. |
| `0.dat` or `*.000` | Compressed application-content archive in later media generations. |
| `content.zip` | Inline generation-3 application archive. |
| `uninstall.exe` | Generated maintenance/uninstall launcher installed with the product. |
| `updates.xml` | Optional update descriptor emitted beside media files. |

## Representative fixtures

[Fixture coverage and regression evidence](parser-implementation.md#coverage).

## Source references

- [install4j documentation](https://www.ej-technologies.com/resources/install4j/help/doc/)
- [install4j media files](https://www.ej-technologies.com/resources/install4j/help/doc/concepts/mediaFiles.html)
- [install4j launchers](https://www.ej-technologies.com/resources/install4j/help/doc/concepts/launchers.html)
- [install4j installer applications](https://www.ej-technologies.com/resources/install4j/help/doc/concepts/installerApplications.html)
- [install4j installer options](https://www.ej-technologies.com/resources/install4j/help/doc/installers/options.html)
- [install4j change log](https://www.ej-technologies.com/install4j/changelog)
- [install4j editions](https://www.ej-technologies.com/install4j/editions)
