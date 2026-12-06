# Unity Hub electron-builder dry-run replay

This replay compares the frozen direct-YAML task in the checkout loader with the configured `electron-builder` task in both the checkout loader and a relocated `Task.Package` + `Source.ElectronBuilder` stage. It runs Core's source binding, the real update decision, and the WinGet dry-run pipeline. The checkout must still bootstrap PackageModule; the stage must not.

Run on Windows in PowerShell 7.4 or later with Pester and powershell-yaml installed:

```powershell
$config = New-PesterConfiguration
$config.Run.Container = New-PesterContainer -Path ./Conformance/task-migrations/unityhub-electron-builder/Replay.Tests.ps1 -Data @{
  EvidencePath = "$PWD/Sandbox/Evidence/task-migrations/unityhub-electron-builder/run-$([guid]::NewGuid())"
}
$config.TestResult.Enabled = $false
Invoke-Pester -Configuration $config
```

The feed is reconstructed from the saved 4.0.2 task state. It puts the ARM64 entry first to test that the task chooses the x64 entry by name rather than position. The local 4.0.1.65535 [reference manifests](reference/manifests/u/Unity/UnityHub/4.0.1.65535/) came from winget-pkgs at `da7953990d5120706510951fa42dcf4f9f7e4a69` under the [reference license](../reference/LICENSE).

The updated case checks the state version `4.0.2`, manifest version `4.0.2.65535`, release date, all four x64/ARM64 NSIS and MSIX URLs, and four byte-identical manifests. The unchanged case reads the feed once and does not add release metadata, download installers, or generate manifests. Both cases check the consumed decision and leave the saved state file unchanged.

The feed and downloads are supplied locally. The installer bodies and signature observations are synthetic, so the replay verifies manifest hashes and validation, not binary metadata, signatures, or live CDN behavior. It sends no messages and makes no live submission.
