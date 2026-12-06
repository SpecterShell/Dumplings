# GitHub release-body Ice migration

This batch moves 391 ordinary GitHub release tasks to a shared Ice handler. Discovery still uses the task's existing source, version extraction and installer selectors. The optional notes come from that discovery response when available. Otherwise, Ice stores the repository, exact tag and numeric release ID. A retry reads the [release by ID](https://docs.github.com/en/rest/releases/releases#get-a-release) or, if discovery supplied no ID, the [release by tag](https://docs.github.com/en/rest/releases/releases#get-a-release-by-tag-name). A different tag, ID or configured repository cannot satisfy the pending lookup. There is no retry against `latest`.

Only `ReleaseNotes` is deferred. The existing formatting, publication time, notes URL and locale selection remain in use. Notes URL entries that used the default locale still do so. The configuration is opt-in:

```yaml
StateFormat: 2
Ice:
  Handler: GitHubReleaseBody
  Repository: owner/repository
  Fields:
  - ReleaseNotes
  RetryRuns: 3
  Locale: en-US
```

Call `Register-DumplingsTaskIce -Context $Context -GitHubRelease $Release` only when the update decision needs metadata. A complete body does not queue deferred work. An unchanged release is not re-registered by these tasks.

## Eligibility

[Collect.ps1](Collect.ps1) is a read-only census of the pre-migration scripts, not a migration command. It matched the complete legacy metadata tail, not just the presence of GitHub or a Markdown command. It required the active three-key package config, direct same-repository discovery, the usual `-replace '^v'` version projection and static first-match asset selectors. The latest tracked release log had to reproduce the installer entries from version-pinned asset names. The local WinGet reference had to supply the target locale and matching installer selectors.

| Gate | Count |
| --- | ---: |
| Scripts mentioning a literal GitHub latest-release endpoint | 1,303 |
| Matched one of the four complete metadata tails | 576 |
| Excluded: nonstandard config or existing Ice state/handler | 27 |
| Excluded: discovery or installer projection outside the supported shape | 110 |
| Excluded: historical assets or selector fields did not reproduce | 15 |
| Excluded: no compatible WinGet reference or target locale | 33 |
| Passed all gates and migrated | 391 |

The first batch covers 379 source repositories and 597 historical installer selections. It preserves 166 English and 84 Chinese explicit notes URL locales, plus 129 English and 12 Chinese cases that inherit the default notes URL locale. Custom note slicing, disabled notes, version remaps, and different lifecycle tails were left alone.

[Fixtures.jsonl](Fixtures.jsonl) records one case per task, including the source log filename, exact tag, expected installer selectors and URL, and a hash of the original script normalized to LF with trailing whitespace removed at EOF. The installer reference fields came from WinGet checkout `da7953990d5120706510951fa42dcf4f9f7e4a69`. Release body text, release IDs and downloaded bytes used in replay are synthetic. The fixtures are not evidence that every migrated package previously had late notes.

## Declared source wave

The pre-migration `Collect.ps1 -DeclaredSource` census found one task declaring `Source.Provider: github-release`. One matched the detached-candidate metadata pattern and passed all history, reference and replay gates. No other task was migrated in this wave, and the shared handler did not change.

Prism's [tracked 0.9.20 release log](../../Tasks/qyzhg.Prism/Log_20251207T121715Z.yaml) records the x64 EXE, x64 MSI and Chinese release URL without a notes entry. Both installer selectors and the `zh-CN` locale are present in the published WinGet reference. [Fixtures.Provider.jsonl](Fixtures.Provider.jsonl) pins that historical tag and the pre-Ice task hash. The replay resolves the real declared provider with a disposable HTTP client, compares complete manifests, and reloads the pending snapshot in a fresh task context before testing wrong and late responses. The late notes are synthetic.

A second direct-API census allowed the task to use the asset URL verbatim. Five [additional tasks](Fixtures.LiteralAsset.jsonl) passed with the original notes layout. Of nine tasks with the comment before the body check, [seven](Fixtures.LeadingComment.jsonl) generated matching before-and-after manifests and recovered late notes for the pinned release. `Sigstore.RekorCLI` was already disabled because upstream stopped publishing Windows builds.

For [14 tasks](Fixtures.TagPrefix.jsonl), `Ice.TagPrefix` records the exact, case-sensitive prefix the publisher puts before the source version. A retry requires both the original numeric release ID and the full tag. The [prefix census](Census.TagPrefix.json) lists the other 44 candidates and why they stayed on their existing workflow. For example, the pinned checkout lacked a WinGet reference for `TobiasStoeckmann.signify` to compare against.

## Offline replay

[Replay.Tests.ps1](Replay.Tests.ps1) reconstructs the legacy metadata block and verifies the original script hash before executing it. For every task it compares complete dry manifest files byte for byte with the migrated output, checks historical asset selection and the resulting URLs, and repeats migration with a missing body over a reference that contains stale notes. It exercises a wrong-tag response followed by late notes on the saved release, with the real delivery command returning `DryRun`. [HandlerStage.Tests.ps1](HandlerStage.Tests.ps1) also checks the bundled helper in an isolated stage, including tag fallback, wrong numeric ID and repository drift.

```powershell
$config = New-PesterConfiguration
$config.Run.Path = './Conformance/ice-github-bulk'
$config.TestResult.Enabled = $false
Invoke-Pester -Configuration $config
```

For an individual task, use a Pester container for `Replay.Tests.ps1` with `-Data @{ Task = @('4gray.iptvnator') }`. The suite uses disposable local manifests and mock HTTP responses. It never runs an installer or submits a live PR.
