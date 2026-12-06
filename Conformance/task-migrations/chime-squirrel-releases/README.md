# Chime Squirrel RELEASES dry-run replay

The replay runs the frozen task with the checkout loader, then runs the configured source in checkout and a relocated `Task.Package` + `Source.SquirrelReleases` stage. Checkout must still bootstrap PackageModule. The stage must not.

Run on Windows with PowerShell 7.4 or later, Pester and powershell-yaml 0.4.12:

```powershell
$config = New-PesterConfiguration
$config.Run.Container = New-PesterContainer -Path ./Conformance/task-migrations/chime-squirrel-releases/Replay.Tests.ps1 -Data @{
  EvidencePath = "$PWD/Sandbox/Evidence/task-migrations/chime-squirrel-releases/run-$([guid]::NewGuid())"
}
$config.TestResult.Enabled = $false
Invoke-Pester -Configuration $config
```

The checked-in `RELEASES` line comes from Amazon's public feed. The raw capture has SHA-256 `8BDF9BB35CB01E485EF4365A14F559440C705AE502201A1A78A59CC09C8E258A`. The [5.23.32129 reference manifests](reference/manifests/a/Amazon/Chime/5.23.32129/) came from winget-pkgs at `da7953990d5120706510951fa42dcf4f9f7e4a69` under the [reference license](../reference/LICENSE).

The update to 5.23.32138 must use the versioned EXE, not the feed's NuGet package. The replay compares state, update decisions, request effects and four byte-identical manifests. It also checks that the manifest pipeline uses Last-Modified from the fixture download response without a separate metadata request. The unchanged case reads the feed once and neither downloads an installer nor generates manifests. The saved state stays unchanged in both cases.

The download bytes and signature observations are synthetic. The replay runs real hashing and manifest validation but skips installer analysis. It sends no messages and makes no live submission.
