# Installer source selection

## Required installer evidence

Version, `RealVersion`, installer URLs, installer selection, architecture, and required installer downloading or parsing determine whether an update is valid. Do not place these operations in a recoverable `try`/`catch`. Let failures stop the task to prevent incomplete state from being written or submitted.

For ordinary updates, discover `Version` and installer URLs before the check. If only `RealVersion` requires installer bytes, read it during enrichment, outside the optional-metadata `try`/`catch` blocks. When the source cannot supply a version at all, use [installer tracking](versionless.md), which acquires and validates the file during the check. See the [release metadata workflow](../release/workflow.md) for the optional fields.

## Selection order

Choose a reliable official source that passes the freshness check below, in this order.

1. Structured vendor or forge API.
2. Product update feed such as electron-updater or Squirrel `RELEASES`.
3. Static HTML download pages.
4. Stable redirect endpoint whose target carries the version.
5. Scoped Playwright when ordinary HTTP cannot expose the version.
6. As a last resort, a versionless installer whose version must be extracted from its downloaded bytes, using a response validator as a prefilter.

Use a [configured reader](../task/dependencies-and-providers.md#using-a-registered-source-reader) when it covers the endpoint. Otherwise retrieve the data in `Script.ps1` with the task's request settings and pass the response text to the [feed converters](../../../use-dumplings-functions/references/feeds.md).

## GitHub release source priority

When official Windows installers are delivered through GitHub releases, prefer that repository's GitHub Releases API for the task's version and installer URLs over electron-updater or tauri-updater feeds. Follow [GitHub releases](pages-and-releases.md#github-releases) to select full installers for the matching product, channel, and architecture. Apply the freshness check below before accepting any source.

Check the application's effective updater source when that evidence is available, including runtime overrides of bundled configuration. If electron-updater or tauri-updater points to a different repository or a non-GitHub source, warn the user. Include both source URLs and any observed version, channel, or artifact differences, and save the evidence. Keep GitHub releases as the preferred task source unless the evidence or the user's decision justifies another source. A YAML or JSON updater feed served from the same repository's corresponding GitHub releases does not by itself establish a different source.

## Discover runtime update sources

When configuration or published source does not expose a usable update endpoint, follow [VM update-source discovery](../../../analyze-winget-installer/references/workflows/vm-network-capture.md#discover-the-update-source). Capture startup checks, use Computer Use for a manual update check, and resolve login requirements with the user. Inspect or decompile application code as a last resort. Verify a recovered source independently before making the task depend on it.

## Reject stale captured sources

Compare captured feeds and APIs with the official download page and, when needed, its installer version. Use `[ChunkVersion]` to compare the same product, channel, architecture, locale, and full-installer class. Account for beta feeds, staged rollouts, architecture lag, and regional releases before declaring a source stale.

If the source remains older, use the download page or its current backing endpoint for `Version` and `InstallerUrl`. Never pair a newer version with an older feed URL. Prioritize current sources regardless of format. A stale source may supply optional metadata only for the matching version.

Record the mismatch in the task-authoring evidence. Recheck a captured source when the publisher updates it later. Its suitability may change.

See [Task example index](../example-index.md) for current task implementations of each source pattern.
