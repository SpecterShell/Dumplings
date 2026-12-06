# Ordinary task dry submissions

These samples exercise the full dry submission path for three ordinary tasks. Every case starts with a regular-file copy of the frozen `State.yaml`. The new release responses and installer bytes are synthetic.

| Task | Prior state | Frozen reference | Discovery exercised |
| --- | --- | --- | --- |
| 4gray.iptvnator | 0.25.0 | 0.25.0 | Select the x64 setup asset after an ARM64 decoy. Run once with Markdown release notes and once with an empty body to compare the missing-notes warning. |
| 7S2P.Effie | 7.5.1 | 7.5.1 | Extract the version from the redirected URL. The task has no enrichment block; submission can still derive a release date from the installer response. |
| Adobe.WorkfrontProof | 2.5.0 | 2.4.0 | Parse the YAML feed, join the filename containing spaces to its base URI, and read the UTC release time. One download supplies both user- and machine-scope manifest entries. |

From the Dumplings root, use separate PowerShell 7.4+ processes with Pester and the repository's normal module dependencies:

```powershell
pwsh -NoProfile -File .\Conformance\task-migrations\ordinary-samples\Replay.ps1 -Phase Before
pwsh -NoProfile -File .\Conformance\task-migrations\ordinary-samples\Replay.ps1 -Phase Control
pwsh -NoProfile -File .\Conformance\task-migrations\ordinary-samples\Replay.ps1 -Phase Compare
```

`Before` executes the frozen legacy scripts and configs and writes `Sandbox/Evidence/task-migrations/ordinary-samples/before.json` once. `Control` only works while the live scripts still match the frozen copies. `Compare` reads the existing oracle without rewriting it. By default it takes each `Script.ps1` and `Config.yaml` from the live task directory. To audit a staging tree, pass `-Phase Compare -CandidateRoot <after-directory>`. Provide both files for all three packages. Each candidate script must differ from its frozen legacy copy. Prior state, source responses and reference manifests still come from the frozen fixtures.

Only the legacy capture loads the `PackageTask` class. `Compare` creates each context through Core's registered task provider and invokes the script with `-Context`. Both paths use fresh task directories, the production dry submission pipeline and the discovery responses in [sources.json](sources.json). The download returns the UTF-8 bytes of `ordinary-sample:<package identifier>` with a fixed Last-Modified header. The harness also supplies the GitHub identity and a fixed unsigned signer observation. It records queue requests before transport and Markdown before terminal rendering. These doubles cover the known I/O of these tasks. They do not sandbox arbitrary scripts.

For a flat-only comparison, build a stage and pass its root to `Compare` in a fresh process:

```powershell
$stage = ./Utilities/Testing/New-DumplingsPluginStage.ps1 -Plugin Task.Package, Network.GitHub, Content.Html, Content.Format -Destination (Join-Path 'Sandbox/Evidence/task-migrations/ordinary-samples' "stage-$([guid]::NewGuid())")
pwsh -NoProfile -NonInteractive -File ./Conformance/task-migrations/ordinary-samples/Replay.ps1 -Phase Compare -StageRoot $stage.FullName
```

This uses the stage's importer and the same task provider, fixtures and oracle comparison. It does not load the PackageModule umbrella or start the Core scheduler. The capture records the loaded stage commands in `flat-commands.json`; the index records the stage layout hash.

The comparison checks final task state, ordered status and logs, parsed persisted state and release log, printed Markdown, every queue payload and its keys, ordered effects and I/O, and relative paths and byte hashes of all generated files. Object member order is immaterial; array order, nulls, absent fields and strings are significant. The timestamp in a state log filename and terminal rendering are not compared. No comparison exceptions apply. The upstream references come from local winget-pkgs commit `da7953990d5120706510951fa42dcf4f9f7e4a69` under its [MIT license](../reference/LICENSE).

On 2026-12-03 the baseline and unchanged-script control each produced four prints, four state writes, 25 queue payloads (6, 6, 6 and 7), four fixture downloads, and four validated dry submissions. Their 16 generated YAML files had 13 distinct hashes. The path-and-hash ledger SHA-256 was `FB7E5AD067AB8A70615A6E6D5E0CA27992F5FD3760FB11859BF9B9F98E37D2EB`. This sample covers updated releases with changed URLs, not the bulk task branch matrix. Live provider behavior, real installer analysis and trust, external delivery, Core hooks, native WinGet and publication remain outside the replay.

## Adobe feed provider

The provider-only replay works from a fresh checkout with the usual PowerShell dependencies and Pester. Pass a new evidence directory:

```powershell
pwsh -NoProfile -NonInteractive -File ./Conformance/task-migrations/ordinary-samples/adobe-feed/Replay.ps1 -Route Provider -EvidenceDirectory (Join-Path $env:TEMP "adobe-feed-$([guid]::NewGuid())")
```

Core binds the candidate's `Source` configuration and runs the reader in a private stage with an offline HTTP fixture. The replay compares all four generated Adobe YAML files byte for byte against the [synthetic dry outputs from the frozen legacy task](adobe-feed/frozen). It does not read `Sandbox/before.json` or contact the publisher.

Use `-Route Direct` to run the ordinary replay with a candidate that calls `ConvertFrom-ElectronBuilderUpdateFeed`. That route still requires the original `-Phase Before` capture described above.
