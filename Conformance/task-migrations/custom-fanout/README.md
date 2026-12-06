# Custom fanout replay

Run from the repository root in PowerShell 7.4 or later with Pester and the normal Dumplings dependencies installed. The default mode runs the current scripts against fixture feeds and checks their expected behavior without reading Sandbox or contacting upstream services.

```powershell
Invoke-Pester -Path ./Conformance/task-migrations/custom-fanout/Replay.Tests.ps1
```

To also compare with frozen scripts, pass an explicit `Baseline` through a Pester container. It must contain one `<task>/Script.ps1` per task. Omit `EvidencePath` to skip writing JSON traces.

```powershell
$container = New-PesterContainer -Path ./Conformance/task-migrations/custom-fanout/Replay.Tests.ps1 -Data @{
  Baseline = "$PWD/Sandbox/Evidence/custom-branch-review/before"
  EvidencePath = "$PWD/Sandbox/Evidence/custom-fanout"
}
Invoke-Pester -Container $container
```
