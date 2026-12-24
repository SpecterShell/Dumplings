# Installer pages and release assets

See the [task example index](../example-index.md) for current implementations of these patterns.

## HTML installer links

`HP.HPCMSL` selects an installer from the response's `Links` and parses its version before checking for updates. Require an unambiguous match in new tasks:

```powershell
$Page = Invoke-WebRequest -Uri $DownloadPage
$Links = @($Page.Links | Where-Object { $_.href -and $_.href.EndsWith('.exe') -and $_.href -match 'product-token' -and $_.href -notmatch 'update|portable' })
if ($Links.Count -ne 1) { throw "Expected one installer link, found $($Links.Count)." }

$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $DownloadPage $Links[0].href
}
```

Filter HTML links using `href` directly; avoid guessing a filename property. Start with the file extension, then add architecture, platform, installer/setup, product, and exclusion predicates that are present in the URL. Use `Contains('.exe')` or `Contains('.msi')` in place of `EndsWith()` when the URL has query parameters. Inspect a parent element only when architecture or product evidence is absent from `href`.

Use [`Join-Uri`](../../../use-dumplings-functions/references/networking.md#join-uri) for relative links. Verify that the selected URL is official. Handle optional HTML release metadata only when the update needs enrichment. See [HTML release notes](../release/html-markdown.md#html-release-notes).

## Atlassian Confluence blogs

`Vivi.Vivi` reads the public Confluence REST blog list and matches the version in the title with digit boundaries, such as `"(?<![\d.])$([regex]::Escape($Context.CurrentState.Version))(?![\d.])"`. It reads the chosen post through `/wiki/rest/api/content/<id>?expand=body.view` and formats the whole `body.view.value` fragment. Join the returned `_links.base` and `_links.webui` as the task does to keep the `/wiki` prefix. Do not use the blocked `/cgraphql` route for this task. Treat this as a source-specific example; other Confluence sites may differ.

## Drupal Views AJAX

`#OpenLogic` uses the site's Drupal Views AJAX endpoint. Read the view name, display ID, path, pager, and exposed filters from the publisher's page. Its response is a JSON command array. Parse the HTML in the `insert` commands, and scope the request to the relevant OS so the pager is not interleaving unrelated rows. Treat pagination boundaries and the absence of extra request headers as properties of the observed view; other Drupal deployments may differ.

## Select full installer assets

Apply the [shared artifact-selection policy](../../../author-winget-manifest/references/package/artifact-selection.md). Keep update-only, delta, and electron-builder portable artifacts out of tasks for a full desktop installer. List candidates before writing a filter and avoid selecting the first file by extension.

`appmakes.Typora` demonstrates a feed whose `download` fields point to update artifacts. Its task replaces `update` with `setup` for every architecture and locale. `Vivaldi.Vivaldi` replaces `stable-auto` with `stable`. Treat such rewrites as source-specific rules: probe every derived URL, verify its version and architecture, and confirm that it is a full installer before using it.

## GitLab releases

For the latest release of a public GitLab.com project, set `Source.Provider: gitlab-release` and a numeric `Source.Options.ProjectId` in `Config.yaml`. Call `Invoke-DumplingsTaskSource` to read the release. The reader preserves `assets.links` in API order, including links to generic packages. Keep installer selection and changelog handling in the task, as Graphviz does. See the [source contract](../../../../../Modules/Dumplings.Plugins/Plugins/Source.GitLabRelease/README.md) for what it supports.

## Codeberg and AtomGit releases

For a public repository's latest release, set `Source.Provider` to `codeberg-release` or `atomgit-release` and `Source.Options.Repository` to `owner/name`. Read the release with `Invoke-DumplingsTaskSource`. Keep asset filtering and locale handling in the task. [LibreWolf](../../../../../Tasks/LibreWolf.LibreWolf/) selects two Windows architectures from Codeberg metadata. [AtomCode](../../../../../Tasks/AtomGit.AtomCode/) selects its portable executable from AtomGit.

## GitHub releases

Prefer `github-release` over other sources (including electron-builder `latest.yml` feeds) whenever the publisher distributes official Windows installers on GitHub Releases. Declare the source in `Config.yaml` as in `grapedjuice.ytm-rs` or `qyzhg.Prism`:

```yaml
Source:
  Provider: github-release
  Options:
    Repository: qyzhg/prism
```

Call `$Release = Invoke-DumplingsTaskSource` in the task after [selecting the source owner](../task/dependencies-and-providers.md#using-a-registered-source-reader). The reader returns the API release object. Keep asset selection and locale handling in the task. Use [`Invoke-GitHubApi`](../../../use-dumplings-functions/references/networking.md#invoke-githubapi) for release lists, specific tags, or other endpoints.

Follow the canonical `grapedjuice.ytm-rs` and `jorgeio.flaco` pattern: keep each `Select-DumplingsAsset` call on a single line without wrapping, place it immediately above its `$Context.CurrentState.Installer +=` block, do not wrap installer additions in `for`/`foreach` loops, and do not add extra `Count` or null-guard throws beyond `Select-DumplingsAsset`:

```powershell
$Release = Invoke-DumplingsTaskSource

# Version
$Context.CurrentState.Version = $Release.tag_name -replace '^v'

# Installer
$MsiAsset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.msi') -and $_.name.Contains('x64') -and $_.name -match 'Prism' -and $_.name -notmatch 'debug|portable|update' } -Label 'x64 Prism MSI'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = $MsiAsset.browser_download_url | ConvertTo-UnescapedUri
}

$ExeAsset = Select-DumplingsAsset -Assets $Release.assets -Predicate { $_.name.EndsWith('.exe') -and $_.name.Contains('x64') -and $_.name -match 'Prism' -and $_.name -match 'Setup' -and $_.name -notmatch 'debug|portable|update' } -Label 'x64 Prism setup EXE'
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = $ExeAsset.browser_download_url | ConvertTo-UnescapedUri
}
```

Write the repository owner and name directly in each requested URL. Use `-replace` for tag cleanup. Build each candidate predicate in this order, using only facts present in the real name or URL. GitHub release assets use `name`. Objects from `Invoke-WebRequest.Links` use `href`.

Keep extension, architecture, platform, product, and installer-form checks as separate predicates joined with `-and`. Replace `$_.name.EndsWith('Setup.exe')` with `$_.name.EndsWith('.exe') -and $_.name -match 'Setup'`. Apply the same rule to `href` filters. Combined suffixes or substrings couple independent requirements and can miss valid naming variations.

1. Require the extension with `EndsWith('.exe')`, `EndsWith('.msi')`, or the expected archive suffix. If a page-link URL has query parameters, use `Contains('.exe')` or `Contains('.msi')` against `href` instead.
2. Require the source architecture token with `.Contains()`, for example `.Contains('x64')` or `.Contains('amd64')`, when one is present. Use it to narrow candidates, but write WinGet `Architecture` only after the installer or payload confirms the architecture.
3. For archives or other ambiguous extensions than `.exe`, `.msi` and `.msix`, require the Windows platform marker with the source's exact spelling and casing on the right-hand side, for example `-match 'Windows'`.
4. Require `Installer`, `Setup`, or another source-specific product-form marker with `-match` when releases contain both installable and non-installable builds, and the installable ones have extensions other than `.msi` and `.msix`. Require `portable` only when authoring the portable package. Otherwise exclude it with `-notmatch`.
5. Prefer the `msvc` build over a GNU build when both are published for Windows.
6. Exclude unwanted variants such as `debug`, symbols, checksums, deltas, updater packages, and electron-builder portable executables.
7. Require the product name with `-match` when one release contains assets for several products.

Use `.Contains()` only for literal architecture tokens and extensions in URLs with query parameters. Use `-match` or `-notmatch` for platform, product, installer form, runtime, edition, channel, and other semantic labels. Escape regex metacharacters when a label must remain a literal substring.

Keep state entries limited to the [selectors and overrides](../manifest/update-contract.md#installer-entry-matching) the task needs. For an archive with a versioned nested path, supply the verified new `NestedInstallerFiles` array and keep the applicable aliases. Do not assume the internal paths match the archive filename.

Map source architecture labels to WinGet values.

| Source labels | WinGet `Architecture` |
| --- | --- |
| `i386`, `i686`, `x86` | `x86` |
| `amd64`, `x64`, `x86_64`, `win64` | `x64` |
| `arm32` | `arm` |
| `aarch64`, `arm64` | `arm64` |
| Bare `arm` | Ambiguous: inspect the installer because it may mean ARM32 or ARM64 |
| `win32` | Ambiguous: inspect the installer because publishers may use it for either x86 or x64 Windows software |
| No binaries | `neutral` only when the package genuinely contains no binary files |

Use filename labels to select candidates, then verify binary architecture. Check the PE machine type, MSI/MSIX package metadata, installer-family metadata, and the architecture of the installed or nested primary executable. For an archive, inspect the configured command and its dependent native files. Do not use a bare `.Contains('arm')` predicate when both ARM32 and ARM64 assets exist because it can select either one.

`1357310795.TboxWebdav` demonstrates Windows, architecture, and `no-runtime` filters for ZIP assets. `astral-sh.uv` demonstrates translating Rust target triples such as `i686`, `x86_64`, and `aarch64`. `A2-Ai.rv` and `houseabsolute.ubi` add `msvc`. `EpicGames.Lore` adds product-name and debug exclusions. `qyzhg.Prism` requires setup for its EXE and differentiates EXE and MSI assets.

`qyzhg.Prism` is the compact example for tag and asset handling with separate NSIS EXE and WiX MSI entries. Select both independent full-installer families when published for the matching release, and filter each family separately. Apply the [artifact-selection policy](../../../author-winget-manifest/references/package/artifact-selection.md#include-independent-installer-families), including its narrower exception for an equivalent InstallShield or Advanced Installer EXE wrapper around the direct MSI. Parse the release date and release body separately by following [Git-hosted release metadata](../release/html-markdown.md#git-hosted-release-metadata).

`7zip.7zip` demonstrates multiple installer families, but each family and architecture must still match the current manifest and current artifact policy.

When releases are files committed to a repository outside release assets, follow `JurgenRathlev.innounp`: call the contents API for the exact folder, extract only filename versions that match the package convention, sort with `[ChunkVersion]`, query the latest commit for that selected path, and build a raw URL pinned to the commit SHA.
