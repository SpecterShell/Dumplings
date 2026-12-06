# Plugin stores

This directory holds plugin repositories, including custom stores for this checkout. Register each trusted store in the root [Preset.yaml](../Preset.yaml), then select its plugins by ID. Core resolves their declared dependencies before importing code. Add more named stores to the same file when using custom plugins.

Copying a repository here does not activate it. Core does not discover or run store-wide `Index.ps1` scripts. Only selected plugins and their dependencies supply commands and lifecycle hooks.

[Dumplings.Plugins](Dumplings.Plugins/README.md) supplies the standard task providers, installer families and WinGet services. Each family retains its own license. Review those terms when selecting or distributing a plugin.
