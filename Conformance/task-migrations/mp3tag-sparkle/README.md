# Mp3tag Sparkle dry-run replay

Run `Invoke-Pester ./Conformance/task-migrations/mp3tag-sparkle/Replay.Tests.ps1` on Windows with PowerShell 7.4 or later, PowerHTML 0.2.0, and powershell-yaml 0.4.12 available locally. Run the suite with the configuration below to keep the runner logs, state observations, and manifests outside Git.

```powershell
$config = New-PesterConfiguration
$config.Run.Container = New-PesterContainer -Path ./Conformance/task-migrations/mp3tag-sparkle/Replay.Tests.ps1 -Data @{
  EvidencePath = "$PWD/Sandbox/Evidence/task-migrations/mp3tag-sparkle/run-$([guid]::NewGuid())"
}
$config.TestResult.Enabled = $false
Invoke-Pester -Configuration $config
```

The test runs the frozen pre-Sparkle task in the normal checkout loader. It runs the replacement with Core's source binding in both that loader and a relocated flat stage with `Task.Package`, `Source.Sparkle`, `Content.Html`, and `Content.Format`. All runs use the real task update commands, HTML parser, and WinGet manifest pipeline. The checkout must still load PackageModule; the staged runner must not load it.

The RSS fixture preserves the publisher's ordering, versions, dates, and release URLs. The shortened changelog, prior WinGet reference documents, and installer bodies are offline test data. The test substitutes network responses and signature observations and skips static installer analysis. It still runs the real manifest hash computation and validation. It checks the task's write, message, and submission decisions without writing state, sending messages, or submitting anything. The persisted state file must stay unchanged and manifest generation must reach the dry-run return.

The update and missing feed date cases compare four manifest files byte for byte, including both architecture URLs and hashes, release notes, and release date. The unchanged case must not fetch the changelog or installers, or produce any manifests.
