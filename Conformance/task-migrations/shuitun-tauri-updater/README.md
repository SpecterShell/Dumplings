# Shuitun Tauri updater dry-run replay

The replay runs the frozen direct-JSON task through the normal checkout loader, then runs the configured source through both that loader and a relocated flat stage. The stage selects `Task.Package`, `Source.TauriUpdater`, `Content.Html`, and `Content.Format`. Checkout must still bootstrap PackageModule, and the stage must not.

Run on Windows with PowerShell 7.4 or later, Pester, PowerHTML 0.2.0 and powershell-yaml 0.4.12 available locally:

```powershell
$config = New-PesterConfiguration
$config.Run.Container = New-PesterContainer -Path ./Conformance/task-migrations/shuitun-tauri-updater/Replay.Tests.ps1 -Data @{
  EvidencePath = "$PWD/Sandbox/Evidence/task-migrations/shuitun-tauri-updater/run-$([guid]::NewGuid())"
}
$config.TestResult.Enabled = $false
Invoke-Pester -Configuration $config
```

The checked-in feed keeps the publisher's `v2.5.4`, timestamp, platform key, and ZIP URL. The notes and signature are fixture values. The raw feed was captured with SHA-256 `2815AC660E90007D1FBBED182CA1B29301D21E7B16607013E1014324BB846AA9`. The [2.5.1 reference manifests](reference/manifests/k/Kapibala/Shuitun/2.5.1/) came from winget-pkgs at `da7953990d5120706510951fa42dcf4f9f7e4a69` under the [reference license](../reference/LICENSE).

The updated case verifies the task strips the leading `v`, uses the full EXE rather than the updater ZIP, formats the zh-CN notes, and writes four byte-identical dry manifests. The unchanged case reads the feed once, then skips metadata, installer downloads, and manifest generation. Both cases compare task state and update effects and require the saved state file to stay unchanged.

The replay runs real task comparison, HTML conversion, hashing and WinGet manifest validation. It substitutes the feed, installer bytes and signature observations and skips static installer analysis. No messages or submissions leave the runner.
