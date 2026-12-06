# Graphviz GitLab release dry-run replay

This replay compares the frozen direct-REST task with the configured GitLab source in the normal checkout loader and a relocated flat stage. The stage selects `Task.Package`, `Source.GitLabRelease`, `Content.Html`, and `Content.Format`. Checkout must still bootstrap PackageModule, and the stage must not.

Run on Windows with PowerShell 7.4 or later, Pester, PowerHTML 0.2.0, and powershell-yaml 0.4.12 available locally:

```powershell
$config = New-PesterConfiguration
$config.Run.Container = New-PesterContainer -Path ./Conformance/task-migrations/graphviz-gitlab-release/Replay.Tests.ps1 -Data @{
  EvidencePath = "$PWD/Sandbox/Evidence/task-migrations/graphviz-gitlab-release/run-$([guid]::NewGuid())"
}
$config.TestResult.Enabled = $false
Invoke-Pester -Configuration $config
```

The release fixture retains the tag, release time, and relevant Windows links in their captured GitLab API order, including debug binaries, checksums, and ZIP archives. The raw response had SHA-256 `F82F9B2F08AD42BFCCF796454A0EA23C0344D7A3AE94268FCF7435BE15FA0583`. The [16.1.1 reference manifests](reference/manifests/g/Graphviz/Graphviz/16.1.1/) came from winget-pkgs at `da7953990d5120706510951fa42dcf4f9f7e4a69` under the [reference license](../reference/LICENSE).

The updated case checks the x86 and x64 release EXEs, the changelog section for 16.1.2, the release time, and four byte-identical manifests. The unchanged case must read the release once and skip the changelog, downloads, and manifest generation. Both compare state and update effects and leave the saved state file unchanged.

The replay runs the real state comparison, Markdown conversion, hashing, and manifest validation. The changelog and installer bytes are fixtures, and signature observation and static installer analysis are not exercised. No messages or submissions leave the runner.
