# Locale identity

## Required identity fields

Every default-locale manifest requires:

- `PackageIdentifier`: the stable, case-sensitive package identity matching the manifest path.
- `PackageVersion`: the release identity shared by every file in the manifest set.
- `PackageLocale`: the BCP-47 language tag for the default metadata, including an evidence-backed region subtag. Follow [Regional locale selection](model.md#regional-locale-selection); do not default a language to its most common country.
- `Publisher`: the publisher identity selected according to the rules below.
- `PackageName`: the user-facing package name selected according to the rules below.
- `License`: the license identifier or classification selected according to the rules below.
- `ShortDescription`: a concise explanation of what the application does.
- `ManifestType`: `defaultLocale`.
- `ManifestVersion`: the schema version used by the complete manifest set.

An additional locale manifest requires only `PackageIdentifier`, `PackageVersion`, `PackageLocale`, `ManifestType: locale`, and `ManifestVersion`. Add optional fields only when localized evidence exists.

These are physical YAML fields. Pass locale metadata including `PackageLocale` to the [logical authoring model](../manifest/model-and-files.md#logical-field-locations); let the serializer write the shared package identity and schema fields.

## Package identifier ownership

For a new package, choose the publisher segment of `PackageIdentifier` from the authoritative company, organization, or individual under which the product retains its identity. Ultimate parent-company ownership does not automatically replace an acquired company's product namespace.

When selecting the publisher segment for an individual or repository-hosted project:

- Prefer the developer's publicly established full name in PascalCase over an all-lowercase handle (for example, `MihaiCristianFarcas.Helio`).
- When no separate publisher organization exists, prefer the verified GitHub owner namespace (for example, `huuufu.DeskUse`) over duplicating the application name (`DeskUse.DeskUse`). Only collapse an owner namespace shaped like `<product>.app` or `use<product>` (created because the product name was already taken) to `<Product>.<Product>`.

Establish these facts separately:

1. Product identity: current product branding, package page, application name, and official store or repository identity.
2. Product developer or author: official product history, About text, documentation, acquisition announcement, and corroborating binary metadata.
3. Installed identity: visible ARP `Publisher`, `DisplayName`, `ProductCode`, and other matching evidence.
4. Corporate ownership: official acquisition, merger, or ownership announcements.
5. Current legal controller: privacy policy, EULA, terms, and other legal pages, which may name a parent company without making it the software author.

Keep these identities separate:

- `PackageIdentifier` publisher segment represents the product's retained publisher/developer identity for a new submission.
- `Publisher` normally preserves the visible ARP publisher for installed-package correlation.
- `Author` identifies the company, organization, or individual that authors or develops the application, which may differ from its ultimate parent or privacy-policy controller.
- `PublisherUrl`, `PrivacyUrl`, `LicenseUrl`, support, and documentation may legitimately point to the acquiring parent company's current sites.
- Authenticode signer is installer provenance evidence. It can corroborate the acquired company's legal name when it aligns with product and acquisition evidence, but should not be used alone.

Acquisition example:

```yaml
PackageIdentifier: 7pace.Timetracker
Publisher: 7pace
Author: 7pace GmbH
PackageName: 7pace Timetracker
PublisherUrl: https://appfire.com/
```

Appfire's [7pace acquisition announcement](https://appfire.com/resources/blog/appfire-acquires-7pace) establishes that Appfire acquired 7pace while the 7pace product identity remained intact. The application remains branded and published as 7pace Timetracker, writes `Publisher: 7pace`, and is signed by `7pace GmbH`. Therefore use the acquired company for `PackageIdentifier` and `Author`, preserve the ARP publisher, and use Appfire's current sites for publisher, privacy, support, and legal URLs.

Use the acquiring parent for `PackageIdentifier` or `Author` only when official evidence shows that the product was actually rebranded, republished, or transferred into the parent's product identity. Acquisition by itself is insufficient.

Do not rename an existing WinGet package merely because ownership changed. Package identifiers are stable identities. Apply this ownership rule when selecting an identifier for a new package, or follow an explicit migration/replacement process when an existing identifier must change.

## Publisher and author

### Publisher

- Always prefer the visible ARP entry's `Publisher` value verbatim in the default locale manifest's `Publisher` field, including its legal suffix and spelling, even when ARP `Publisher` equals `DisplayName` (for example, `Tether`, `Pierlink`, `Orbit`, `Ressac`) or reports a base-framework string (for example, `The Chromium Authors`). Put the actual developer, brand, or legal organization in `Author` when it differs from ARP `Publisher`.
- Do not move a single-installer ARP `Publisher` into `AppsAndFeaturesEntries[0].Publisher` just to substitute an organization or repository-owner name into the locale manifest's `Publisher`. Only keep `AppsAndFeaturesEntries[].Publisher` when multiple installers in the same manifest write different ARP `Publisher` strings or when a localized ARP `Publisher` has no corresponding locale manifest.
- If the visible ARP entry has no `Publisher`, use another authoritative publisher identity, normally the same organization or person selected for `Author`.
- A substituted manifest publisher cannot participate in name-and-publisher matching against an ARP entry that has no publisher. It does not interfere with matching when `ProductCode`, `UpgradeCode`, `PackageFamilyName`, or another independent identity field provides the match.
- Do not assume the substitution is harmless when no independent matching identity exists. Record that the installed entry cannot be correlated by normalized name and publisher alone.

WinGet records the ARP registry key as `ProductCode` independently of `Publisher`. It adds an installed publisher only when the ARP `Publisher` value is a string, and constructs normalized name-and-publisher references only when both collections contain values. See winget-cli [`ARPHelper.cpp`](https://github.com/microsoft/winget-cli/blob/master/src/AppInstallerRepositoryCore/Microsoft/ARPHelper.cpp), [`CompositeSource.cpp`](https://github.com/microsoft/winget-cli/blob/master/src/AppInstallerRepositoryCore/CompositeSource.cpp), and [`ARPCorrelation.cpp`](https://github.com/microsoft/winget-cli/blob/master/src/AppInstallerRepositoryCore/ARPCorrelation.cpp).

### PublisherUrl

Use the official publisher homepage:

- Usually use the site root corresponding to `PackageUrl`. For `PackageUrl: https://www.google.com/chrome/`, use `PublisherUrl: https://www.google.com/`.
- For a repository-hosted package, prefer the publisher's official website linked from the repository owner profile.
- If no separate official site exists, use the repository owner profile, such as `https://github.com/example`.
- Do not use a third-party download site, company-information directory, or repository releases page.
- Do not derive `PublisherUrl` from a demo, playground, sample, staging, or hosted product instance unless that page is also the publisher's official public homepage. Prefer the publisher's organization site or official repository-owner profile.

### PublisherSupportUrl

Use, in order of preference:

1. The official product support page.
2. The publisher's official contact page.
3. The repository issue tracker for a repository-hosted project.

Do not use a `mailto:` link.

### PrivacyUrl

Use the official privacy policy. Look for it in the site's header, footer, navigation menu, login or registration page, or a privacy document in the official repository. Prefer a package-specific policy when one exists.

Under [Windows Package Manager policy 1.5.1](https://github.com/microsoft/winget-cli/blob/master/doc/windows/package-manager/package/windows-package-manager-policies.md#15-personal-information), a product that accesses, collects, or transmits personal information should maintain a privacy policy and provide its `PrivacyUrl` in the submission. Local-only processing does not establish an exemption. If no applicable policy exists, record the missing evidence and ask the publisher for a publicly readable policy. Do not invent a URL or substitute a site's unrelated website-only policy.

### Author

- For an organization or company, use its full legal name, such as `Microsoft Corporation`, `Google LLC`, `Beijing Microlive Vision Technology Co., Ltd.`, or `Spotify AB`.
- For an individual, use the person's full name over a handle when the full name is publicly established. When only a handle is public, omit `Author` unless `PackageName` equals `Publisher` and the handle differs from `Publisher`.
- Determine who authors or develops the application from the package page, product history, documentation, About page, official repository or store profile, and acquisition announcements. Do not substitute the ultimate parent company merely because it owns the developer.
- Privacy policies, EULAs, terms, and legal pages can identify the current owner or legal controller without identifying the product's author. Use them as ownership context; do not copy them automatically into `Author`.
- Treat the ARP entry, executable metadata, and installer signing certificate as supporting evidence. A valid certificate proves who signed that binary and can corroborate a legal developer name when other official evidence agrees.
- Do not use a certificate subject as the sole source for `Author` or the `PackageIdentifier` publisher segment. Signing services, build vendors, and stale certificates remain possible.
- For publishers in mainland China, ICP registration and corporate registry information can provide corroborating evidence. Services such as [QCC](https://www.qcc.com/) and [Tianyancha](https://www.tianyancha.com/) are evidence sources only. Never use them as publisher or package URLs.
- Cross-check developer, brand, ownership, and legal identities independently when evidence differs. An acquisition changes ownership context, but the acquired company can remain the correct `Author` and identifier namespace.
- Do not infer or expand a legal name from a brand, account name, certificate subject, or domain without current official corroboration.
- Author `Author` in the default locale manifest whenever the evidence identifies the developer. The field is optional in the schema, which makes it easy to drop by omission and hard for a reviewer to notice; treat a missing `Author` as an incomplete identity block. Non-default locales inherit it, so do not copy the value into them.

## Package identity and URLs

### PackageName

Start from the visible ARP `DisplayName` and remove only text that is not part of the package identity:

- Remove the release version, architecture, unnecessary bracketed qualifiers, and unrelated text such as `Uninstall Only`.
- Preserve the major version when separate package identifiers track major release lines. For example, use `Microsoft .NET Windows Desktop Runtime 7` for `Microsoft.DotNet.DesktopRuntime.7`.
- Preserve architecture when separate identifiers track architectures. For example, use `Microsoft Visual C++ v14 Redistributable (x64)` for an x64 `Microsoft.VCRedist` package.
- Preserve the release channel when separate identifiers track channels. For example, use `PixPin (Beta)` for `PixPin.PixPin.Beta`.
- Do not remove a qualifier that distinguishes this package from another package identifier.

For an additional locale, include `PackageName` only when installer parsing or VM evidence provides that locale's ARP `DisplayName` and the name remains different from the default `PackageName` after the cleanup above. Omit it when the installer has no evidenced name for that locale or the cleaned name equals the default. The locale then inherits the default name. Do not copy the default name, translate a brand, or use translated website text to manufacture an override.

For example, if both the default and Chinese ARP entries name the application `Prism`, omit `PackageName` from `zh-CN`. If the Chinese installer instead writes a distinct localized product name, use that evidenced name after removing non-identity text.

### PackageUrl

Use an official URL in this order of preference:

1. The package's product or download page.
2. The package homepage.
3. The official source repository page.

For repository-hosted packages, use the repository page and avoid its releases page. Never use a third-party download or software-listing page.

Do not use a live demo, sample deployment, playground, staging site, or hosted tenant as `PackageUrl` merely because it runs the product. Use a page whose purpose is to introduce, document, or distribute the product. A page that opens directly into an application, asks for demo credentials, or presents sample data without stable product information is deployment evidence and does not qualify as a product page.
