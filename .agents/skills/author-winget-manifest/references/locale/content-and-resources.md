# Locale content and resources

## License and copyright

### License

- For an open-source package with a valid SPDX license, use its [SPDX license identifier](https://spdx.org/licenses/), such as `MIT`, `Apache-2.0`, or `GPL-3.0-only`. Verify that the repository or distributed source actually contains the full license text that grants permission, whether in a license file, complete source-file headers, or another complete license section. Search the SPDX list when the identifier is unfamiliar.
- Use `Freeware` for a non-open-source package that is explicitly free to use and is not shareware.
- Use `Proprietary` when the package uses a proprietary license and should not be classified as freeware, or when no more specific public classification is available.
- Do not treat a copyright notice, source-available statement, public repository, license badge, package metadata value, or a README sentence that merely names a license as the license grant. If the project claims an open-source license but provides no license text, do not write that SPDX identifier. Use `Freeware` when the publisher still clearly distributes the application for free. Otherwise use `Proprietary` until authoritative terms are available.

Translate non-SPDX license labels for each manifest's `PackageLocale`, including the default locale. In `zh-CN`, translate `Proprietary` to `专有软件` and `Freeware` to `免费软件`. Keep SPDX identifiers unchanged. Follow the [license localization rules](model.md#non-url-fields).

### LicenseUrl

- For an open-source repository, link to the rendered license file on the repository's default branch using a stable branch alias `HEAD`, for example `https://github.com/CherryHQ/cherry-studio/blob/HEAD/LICENSE`. Apply this `HEAD` rule to every GitHub `/blob/`, `/tree/`, and `/raw/` URL across the manifest (`LicenseUrl`, `CopyrightUrl`, `PrivacyUrl`, and `Documentations`); never pin `/blob/main/`, `/blob/master/`, or version tags.
- When a repository is dual-licensed (or multi-licensed) across multiple license files, link `LicenseUrl` to the README's License section or equivalent official page stating the dual/multi-license grant (for example, `https://github.com/joordih/krad-ade#license`) instead of picking only one license file.
- Do not use a README license badge, heading, or one-line license claim as `LicenseUrl` when the linked page does not contain the license text. Omit `LicenseUrl` unless another official page provides the applicable terms.
- For proprietary or freeware applications, use the official license agreement, terms of service, or end-user license page.
- The site footer, login page, and installer wizard are useful discovery locations. A URL written to the manifest must remain publicly accessible without running the installer.

### Copyright

Use the package's copyright statement from the application About page or window, the official site footer, or the PE `LegalCopyright` version-resource field. Also check the product license linked by `LicenseUrl`, including MIT or Apache-2.0 projects and associated `NOTICE` files, and the publisher's copyright or legal page linked by a qualifying `CopyrightUrl`. Preserve the published wording and year range. Exclude unfilled license-template placeholders and notices that apply only to third-party components.

### CopyrightUrl

- Omit `CopyrightUrl` when `License` is an open-source license and `LicenseUrl` already points to that license.
- Consider it for an open-source package only when the official package or publisher site provides separate terms of service, an additional license, or another legal document beyond the open-source license.
- Add it only when the separate document both governs rights beyond `LicenseUrl` and contains copyright or intellectual-property terms asserted by the publisher.
- Do not use a DMCA notice, takedown policy, infringement-reporting page, or other page that merely discusses third-party copyright enforcement.
- Do not duplicate `LicenseUrl`. Omit `CopyrightUrl` when no qualifying public publisher document exists.

## Descriptions and discovery

### ShortDescription

Write a concise, neutral explanation of what the package does. Do not use descriptions such as "installer for PackageName" and do not invent capabilities unsupported by official evidence.

### Description

Use a longer official product description when it adds useful detail beyond `ShortDescription`. `Description` supports multiline text, usually written as a YAML literal block with `Description: |-`. Combine relevant introduction, feature, and capability sections from the official product page or repository README in source order. Preserve useful paragraphs, section labels, and plain-text feature lists.

Select sections that explain the application. Exclude installation and build instructions, download links and checksum sections, screenshots and videos, badges, license and copyright text, sponsors, and donation requests. Keep useful textual feature explanations beside screenshots while omitting the media. Put license and copyright evidence in their dedicated fields.

Convert selected HTML nodes or Markdown sections with `Get-TextContent | Format-Text`, using `Convert-MarkdownToHtml` first for Markdown. See the shared [text and structured-data functions](../../../use-dumplings-functions/references/content-data.md) for these contracts. Review the selected sections before conversion; avoid passing the entire README. Light edits for neutrality and clarity are allowed without changing factual claims. Keep the result within the schema's 10,000-character limit by removing less relevant material.

Examples from packages authored between January and June 2026 and maintained by Dumplings:

- [hellodigua.ChatLab 0.9.3](https://github.com/microsoft/winget-pkgs/blob/84a62fd01198b9002a8a46bcbee5a38500aba2a7/manifests/h/hellodigua/ChatLab/0.9.3/hellodigua.ChatLab.locale.en-US.yaml) combines an introduction and supported chat sources with a core-feature list covering privacy, analysis, and visualization.
- [codedogQBY.ReadAny 1.3.1](https://github.com/microsoft/winget-pkgs/blob/5fb2b1ff96bba80c7a4869e012b10fa61a270adb/manifests/c/codedogQBY/ReadAny/1.3.1/codedogQBY.ReadAny.locale.en-US.yaml) combines a brief introduction with several feature sections, including reading, annotation, speech, statistics, and synchronization.

Product introductions and feature descriptions belong in `Description`. Keep `ReleaseNotes` limited to changes in the selected release and follow the [release-note rules](#release-notes).

### Moniker

Do not derive `Moniker` automatically for a new package. Supply it as a [package-model field](../manifest/model-and-files.md#logical-field-locations) only when explicitly required; the serializer places it in the default-locale document. Preserve an existing package's established moniker unless evidence shows that it is incorrect.

### Tags

- Use short, relevant, lower-case search terms.
- Separate words within one multiword tag with hyphens; avoid spaces or underscores.
- Do not hyphenate a term merely to combine unrelated keywords.
- Use existing winget-pkgs manifests as style examples, but verify that every retained tag describes the current package.
- Avoid publisher names, generic terms such as `software`, and speculative capabilities that do not improve discovery.
- Describe user-facing purpose, workflows, formats, or capabilities. Add language or framework tags such as `electron`, `tauri`, or `rust` only when the package itself contributes to that framework. The toolkit an application is built with is not something users search for, so a Tauri or Electron application gets no `tauri` or `electron` tag.
- Omit generic application-form tags such as `desktop`, `cli`, and `command-line`.
- Use `ai` for AI software in the default locale and `人工智能` in zh-CN. Do not keep `ai` alongside `人工智能`. Split `ai-agent` and `ai-coding-agent` into searchable terms such as `ai`, `agent`, `code`, and `coding` (`人工智能`, `智能体`, `代码`, `编程`). Compare DS-Bot, Claude Code, and MiMoDesktop for similar applications, retaining only relevant capabilities and no unrelated brands. Do not reach for `generative-ai` or `生成式AI`.
- Translate `llm` as two zh-CN tags, `大模型` and `大语言模型`; the default locale keeps `llm`.
- In an additional locale manifest, translate tags that have natural, useful localized search terms.
- If no tags are translatable, omit `Tags` from the additional locale to inherit the default array.
- If only some tags are translatable, supply the complete intended localized array because `Tags` arrays do not merge. Keep invariant technical terms and replace only the terms that have useful translations.
- Translate a compound tag as one localized term. Do not carry the English hyphen into the translation and do not insert a space: write `SSH配置`; do not write `ssh-配置` or `SSH 配置`.
- Sort and deduplicate `Tags` deterministically with the `en-US` culture in every default and additional locale manifest.

The manifest serializer sorts and deduplicates `Tags` with the `en-US` culture. It does not choose search terms or translate them.

## Agreements and documentation

### Agreements

Add `Agreements` only when unattended installation requires explicit license acceptance through installer arguments, such as `ACCEPT_EULA=1` for `Microsoft.PowerBI`.

- `AgreementLabel`: a concise name for the agreement.
- `AgreementUrl`: the official public agreement URL.

Do not add an agreement merely because every application has a license or terms of service. Keep installer acceptance switches in the installer manifest as well.

### Documentations

Use `Documentations` for official manuals, getting-started guides, administration guides, or troubleshooting pages.

- `DocumentLabel`: a short label based on the page title, URL, or link text, such as "Documentation", "User Guide", or "Wiki".
- `DocumentUrl`: the official documentation URL.
- For a package hosted in a GitHub repository, check whether the repository has an enabled, populated Wiki and add that official Wiki when it provides useful package documentation.
- Do not duplicate `PackageUrl` or marketing pages. Put support and contact pages in `PublisherSupportUrl`.
- Do not put README pages, CHANGELOG files, Terms of Service, or Privacy Policies into `Documentations`; those belong in `PackageUrl`, `ReleaseNotesUrl`, `LicenseUrl`, or `PrivacyUrl`.
- In an additional locale manifest, include `Documentations` only when at least one `DocumentLabel` has a useful translation. Translate the labels and supply the complete intended array, including each corresponding URL. In `zh-CN`, use `文档` rather than `官方文档` for a general documentation label.
- If the labels are proper names, technical identifiers, or otherwise not translatable, omit `Documentations` from the additional locale manifest and inherit the default-locale array.

## Release notes

Use this section for `ReleaseNotes` and `ReleaseNotesUrl` in default and additional locale manifests. Follow [release date evidence](../package/release-date.md) for the installer manifest's `ReleaseDate`.

### Find the source

Git-hosted applications may publish installers through repository releases even when the application itself is closed source. Treat the official repository and its release pages as valid first-party sources. `InTheLoop.LoopEmail` is an example of this distribution model.

For GitHub, GitLab, Gitea, Codeberg, Bitbucket, Gitee, GitCode, and similar platforms, inspect release-note sources in this order:

1. The body of the exact release that provides the selected desktop installer.
2. A version entry in a repository-root release history such as `CHANGELOG.md`, `RELEASES.md`, or `CHANGES.md`, including case and naming variants.
3. The desktop application's official homepage, documentation, support site, or dedicated release-history page.

If the locale of a GitHub release's notes is uncertain, read substantive notes from past releases of the same project. Compare language headings, spelling, and localization patterns with the current release, then follow [regional locale selection](model.md#regional-locale-selection). Use past releases only to clarify the locale. Keep the selected version's own notes and record uncertainty if the locale remains unresolved.

A release body is not valid release notes merely because it exists. Reject an empty body, a body containing only the version/title, a body containing only a bare `Full Changelog: .../compare/...` link with no change items, generated assets or download links, checksums, or other text that does not describe product changes. For example, the [ImageMagick 7.1.2-27 release](https://github.com/ImageMagick/ImageMagick/releases/tag/7.1.2-27) contains no substantive change list, so use the repository release-history files or official site instead.

For applications not released through a Git platform, search the official site footer, download page, support pages, and documentation. Confirm that the selected page describes the Windows desktop application. Do not use platform-service updates, server-only changes, web-product updates, or mobile-app release notes for a desktop manifest.

Record two sources separately:

- The raw HTML or Markdown source used to build `ReleaseNotes`.
- The human-readable official page used as `ReleaseNotesUrl`, preferably a version-specific release page or changelog anchor; avoid raw-content URLs.

### Format the release text

Use the selected version-specific desktop release-note source. Do not summarize, paraphrase, or rewrite it. Scrape the raw HTML or Markdown, remove only unrelated material such as download links, asset tables, checksums, mobile-only changes, or platform updates, then preserve the remaining processed text verbatim. Always cross-check task dry-run output against the actual upstream release or changelog text; dry runs prove only what the script emits, not upstream accuracy. Do not fabricate or copy notes from old State or memory when the upstream release or tag no longer exists.

Place release-note filtering in the task script after extracting and splitting by locale, before writing State/Log values — not during manifest packaging or Ice post-processing.

- **Keep substantive changelog content:** Preserve headings (such as `## What's Changed`, feature/fix sections), lists, PR/issue links, `by @user` attributions, normal documentation links, and `Full Changelog: https://.../compare/...` links. Do not drop heading nodes or strip `Full Changelog` compare links; exclude `Full Changelog` only when it appears as an `h1`–`h6` heading or as a bare non-link range (such as `v1.0.0...v1.1.0`). Do not add post-filter empty checks — if nothing substantive remains after filtering, treat the release as having no substantive notes.
- **Remove download, installation, and artifact sections:** Remove installer download links (`.exe`, `.msi`, `.msix`, `.zip`, CDN direct links), SHA-256/checksum lines, build/platform artifact tables, `## Download`, `## Installation`, `## Checksums`, and `## Assets` sections, and updater download blocks. Judge by whether the section describes installers or build artifacts, not by the presence of links alone; do not strip all links or drop product feature bullets that mention "installer". When a download section sits in the middle of the body, remove only that section without truncating following content.
- **Split multilingual bodies before filtering:** When a release body is bilingual or multilingual, split it by locale first and filter each locale separately. Judge language by content (ignoring product names, versions, code, and URLs). Never write one language's release notes into another locale manifest, and never fabricate translated notes when upstream publishes only one language.
- **Preserve contributor sections unless over length:** Do not remove `## New Contributors` or `## Contributors` by default on short notes. Only trim auto-generated contributor or verbose trailing sections when the formatted text exceeds the 10,000-character schema limit, without truncating core changes.

Remove decorative asterisks (`*`) and superscript annotation markers, including HTML `<sup>` references, before writing `ReleaseNotes`. Convert asterisk list bullets to `-` and let the Markdown-to-text pipeline remove emphasis delimiters. Keep explanatory text that affects the meaning of a change. Preserve literal characters in code, filenames, and mathematical expressions without applying a blanket replacement.

Omit entire download and hash/checksum sections, especially in GitHub release bodies. Remove their headings, asset lists, checksum tables, hash values, and verification instructions. Removing only the heading leaves the unwanted content in the manifest. Preserve actual change entries that discuss downloads or hashing as product features.

Filter by the source's observed headings and section boundaries before `Get-TextContent`. The task-authoring [section-filtering recipe](../../../author-dumplings-task/references/release/html-markdown.md#skip-download-and-hash-sections) shows a persistent `$Skip` flag and lists current task examples. Skip standalone asset-hash tables too. If no product changes remain, omit `ReleaseNotes` and look for a substantive changelog or official release-history page.

Use the [shared HTML, Markdown and text workflow](../../../use-dumplings-functions/references/content-data.md) to turn the selected content into manifest text. Use the `hardlinebreak` Markdown extension when the source presents single newlines as visual line breaks.

Filter irrelevant sections from the raw source before the conversion pipeline when possible. If filtering the parsed HTML is safer, select only the release-note nodes before `Get-TextContent`. Do not reconstruct the remaining content in different words. The output of `Format-Text` is the manifest text. Omit `ReleaseNotes` when no reliable version-specific desktop text exists.

Task updates clear old `ReleaseNotes` before applying new locale entries. Review `ReleaseNotesUrl` separately: an old version-specific URL is not evidence for the new release and may need explicit replacement or removal.

### Choose the release-notes URL

Use the human-readable official page that supports the selected text. Prefer the exact Git-platform release page when its body contains valid desktop release notes. When text came from a repository release-history file, use its rendered file page with a version anchor when available. Otherwise use the versioned desktop release-history page on the official site.

Do not use a release URL whose body is empty or unrelated merely because the installer asset is attached there. In that case, point to the fallback changelog or official desktop release-notes page. Do not use raw-content URLs as `ReleaseNotesUrl` when a rendered page is available.

Omit `ReleaseNotesUrl` from an additional locale manifest when that locale does not carry localized `ReleaseNotes`. Keeping `ReleaseNotesUrl` in a secondary locale when task scripts only update the default locale leaves stale URLs behind on future upgrades.

## Purchase and installation information

### PurchaseUrl

Use the official purchase, subscription, pricing, or entitlement page. Omit it when the package has no purchase option. Donation pages do not qualify.

### InstallationNotes

Do not author this field for new packages. Leave it out unless the maintainers ask for it in review; behavior that belongs to the installer (service, tray icon, ports, drivers, first-run steps) is described in the package description, the installer evidence in the PR body, or the upstream documentation. An existing manifest keeps the field it already has, and a reviewer request is the only reason to add one back.

## Icons

Do not author `Icons` for winget-pkgs manifests in this workflow. The WinGet source index builder supplies this field when building the public source index.

The schema supports `IconUrl`, `IconFileType`, `IconResolution`, `IconTheme`, and `IconSha256`. Leave these fields to the source index builder.

## Sources

- [winget-pkgs authoring guide](https://github.com/microsoft/winget-pkgs/blob/master/doc/Authoring.md)
- [Configured authoring revision and schema](../manifest/model-and-files.md#file-set)
- [SPDX license list](https://spdx.org/licenses/)
