# CTerm Gitee release dry-run replay

The replay runs the frozen authenticated REST task through the checkout loader, then runs the configured source in checkout and a relocated `Task.Package` + `Source.GiteeRelease` + `Content.Format` stage. The checkout must still bootstrap PackageModule. The stage must not.

Run on Windows with PowerShell 7.4 or later, Pester, and powershell-yaml 0.4.12:

```powershell
$config = New-PesterConfiguration
$config.Run.Container = New-PesterContainer -Path ./Conformance/task-migrations/cterm-gitee-release/Replay.Tests.ps1 -Data @{
  EvidencePath = "$PWD/Sandbox/Evidence/task-migrations/cterm-gitee-release/run-$([guid]::NewGuid())"
}
$config.TestResult.Enabled = $false
Invoke-Pester -Configuration $config
```

The release fixture keeps the captured Gitee tag, creation timestamp, and four assets in API order. The zh-CN notes are fixture text. The public response was captured without credentials and had SHA-256 `7DAC9779B043B4AC4FCD092E5A924694911D8AD3349EBF38ACA34EFA569FA81B`. The [4.1.2 reference manifests](reference/manifests/c/CTerm/CTerm/4.1.2/) came from winget-pkgs at `da7953990d5120706510951fa42dcf4f9f7e4a69` under the [reference license](../reference/LICENSE).

The update to 4.1.3 must pick the installer EXE over the ZIP and source archives, keep the release URL and zh-CN notes, and write four byte-identical dry manifests. A same-version URL change must keep the metadata and write and message decisions without downloading or generating manifests. The unchanged case reads the release once and skips those effects. Every case leaves the saved state unchanged.

The replay uses a fake Bearer token, synthetic installer bytes, and fixed signature observations. It checks authentication in both source paths and runs the real hashing and manifest validation. It skips installer analysis and makes no live submission.
