# LibreWolf Codeberg release dry-run replay

The replay runs the frozen direct-REST task through the checkout loader, then runs the configured source in checkout and a relocated `Task.Package` + `Source.CodebergRelease` stage. Checkout must still bootstrap PackageModule. The stage must not.

Run on Windows with PowerShell 7.4 or later, Pester, and powershell-yaml 0.4.12:

```powershell
$config = New-PesterConfiguration
$config.Run.Container = New-PesterContainer -Path ./Conformance/task-migrations/librewolf-codeberg-release/Replay.Tests.ps1 -Data @{
  EvidencePath = "$PWD/Sandbox/Evidence/task-migrations/librewolf-codeberg-release/run-$([guid]::NewGuid())"
}
$config.TestResult.Enabled = $false
Invoke-Pester -Configuration $config
```

The release fixture retains the tag, publication time, release page, and relevant Windows assets from the captured Codeberg response. It includes MSIX, portable ZIP, and checksum links alongside the setup EXEs, in API order. The raw response had SHA-256 `A715031FA43623D846B1A074D46E940229D7DB106D317BEE88A05273E1201CA4`. The [161.0-1 reference manifests](reference/manifests/l/LibreWolf/LibreWolf/161.0-1/) came from winget-pkgs at `da7953990d5120706510951fa42dcf4f9f7e4a69` under the [reference license](../reference/LICENSE).

The updated case verifies both setup URLs, the UTC release date, the release page, and four byte-identical dry manifests. A same-version URL change must retain metadata and the write and message decisions without downloading or generating manifests. An unchanged release must read the release once and skip those effects. Every case leaves the saved state file unchanged.

The installer bytes and signature observations are synthetic. The replay runs real hashing and manifest validation but skips installer analysis. No messages or submissions leave the runner.
