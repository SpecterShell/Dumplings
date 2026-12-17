# Updating an existing package PR

## When to use

Configure `ExistingPackage` on a [WinGet.Publication](../../../../../Modules/Dumplings.Plugins/Plugins/WinGet.Publication/README.md#pr-policy) instance when a package already exists in the reference repository and its next version is awaiting review. Updating an eligible PR preserves its number and review history. The default is `NewPullRequest`, which uses the published reference and creates a new PR.

## Configuration

Set `ExistingPackage` on the publication instance in `Presets/winget-publication.yaml`:

```yaml
ExistingPackage:
  Action: UpdatePullRequest
  TrustedAuthors:
  - trusted-maintainer
  SearchLimit: 30
```

An individual task can also override the action in its `Config.yaml` via `WinGetExistingPackageAction: UpdatePullRequest` or `NewPullRequest` (while trusted authors and search limits stay owned by the publication instance).

`Action` accepts `NewPullRequest` and `UpdatePullRequest`. The default, `NewPullRequest`, uses the published reference and the normal submission path without searching for a PR template. `UpdatePullRequest` searches trusted open PRs and uses the selected manifests as the template. If none qualifies, normal new-PR submission continues.

The search limit defaults to 30 results per account, with a supported range of 1 through 100. Missing packages use the separate [pending-package policy](pending-packages.md).

## Eligible PRs

The selector accepts one added manifest version of the exact package. That version must be newer than the latest version in the configured reference repository. The PR may also remove one older published version. Every file in that older version must be removed, including all localizations. A base-tree comparison verifies the complete removal.

GitHub may report files moved between version directories as renames. Dumplings treats each rename as an addition at the new path and a removal at the old path. Both paths must belong to the same package and pass the complete-version checks above. This also applies when only some files are reported as renames.

Modified published files, unrelated changes, multiple additions, multiple removed versions, drafts, closed PRs, and merged PRs are ineligible. An identifier migration uses normal new-PR submission. Keep the reference checkout or fork synchronized before running the task.

The highest eligible manifest version wins, followed by PR update time and PR number for ties. A generated version below the selected version is rejected. Incomplete search results and failed searches are errors. Rejected candidates are logged, and a search with no eligible reference uses the normal submission path.

## In-place behavior

The shared updater checks the captured PR head, complete file delta, and branch permissions. It replaces the unmerged version in one commit and preserves any captured published-version removal. Already deleted files are not deleted a second time. Published files outside the approved removal remain untouched.

`RemoveLastVersion: true` can add removal of the latest published version to an addition-only PR. An unchanged installer URL can request the same removal automatically. If the PR already removes a different version, an explicit removal fails so the PR never expands to delete two versions. An inferred removal warns and preserves the existing removal plan. A failed inferred removal read also warns, matching normal submission behavior. The published version must be available on the PR branch before a new removal can be added.

`RemoveLastVersion: false` prevents a new removal. It does not restore files that the selected PR already removes.

The PR title stays a `New version` title when the version is newer than the published reference, even if it equals the selected PR version. Identical content needs no commit, but a stale title can still be repaired. The existing [PR-author credential map](pending-packages.md#pr-author-credentials) applies to title edits. In-place failures do not silently create a replacement PR, and other PRs are not closed by this path.

## Validation

Use the [dry-run recipe](pending-packages.md#validate-before-enabling-writes). Review the selected PR, generated manifests, title, and removal plan before enabling writes.

`WinGet.Publication/Libraries/WinGetPublicationReference.psm1` owns the shared selector and verification checks. `WinGet.Publication/WinGet.Publication.psm1` applies the existing-package policy and durable in-place updates.
