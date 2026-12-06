# AtomCode release replay

The frozen task is the direct AtomGit REST reader. The candidate uses `Source.AtomGitRelease` with `Repository: atomgit_atomcode/atomcode`. Replay compares both task state and consumed update decisions on the checkout loader and a relocated flat stage. The flat case rejects any checkout umbrella import.

The fixture preserves the observed `v5.2.10` tag, offset-bearing timestamp, and selected asset records from the public latest-release endpoint. It keeps the release-note line recorded in the checkout's task state and omits other response fields and assets. The offline WinGet reference is a reduced copy of the 5.2.9 manifest set from revision `da7953990d5120706510951fa42dcf4f9f7e4a69`. Installer bytes are synthetic. No installer is fetched or executed, and no state, messages or submissions leave the scratch project.

The updated case compares four generated manifests byte for byte. The same-version URL-change case checks enrichment without a submission. The unchanged case checks that metadata and install effects are skipped. Each case allows exactly one request for the release feed.

```powershell
$config = New-PesterConfiguration
$config.Run.Path = @(
  './Conformance/flat-plugins/AtomGitReleaseSourceProvider.Tests.ps1'
  './Conformance/task-migrations/atomcode-atomgit-release/Replay.Tests.ps1'
)
$config.TestResult.Enabled = $false
Invoke-Pester -Configuration $config
```
