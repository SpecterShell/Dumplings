# Direct checksum migration

Huya and Polyv keep their HEAD CRC64 validator and original version reader. The old root `Hash` is opaque HTTP evidence. The previous `Installer[0].InstallerSha256` establishes byte identity. Xink and Adobe hash every download and map their previous installer SHA256 by index without a root validator field. All four previously submitted lower versions unconditionally and retain that behavior through `AllowRollback`.

Adobe uses the published API version as its reader key, so a version change with identical bytes is still detected. Its download callback makes a GET with the original daily cache buster and writes to the tracker's destination. The installer URL in state and the outgoing manifest has no date parameter. The replay covers this difference using both unchanged and changed installer bytes.

The first check downloads and reads the installer even when the old header matches. With the same bytes and version, it records tracking evidence without publishing and preserves the accepted installer and locale fields. Later matching headers can skip downloading if the download response established the validator. Header churn with identical bytes no longer attempts submission. Same-version byte changes still submit through the normal duplicate PR checks, without the legacy `IgnorePRCheck` override. The tracked file is retained for manifest generation and cleaned up when the task is disposed. The tracker also owns request transport and fallback behavior; these fixtures do not establish live delivery parity.

Altova remains on its original flow: the vendor header cannot stand in for locally verified installer bytes, and the CAB/MSI reader, per-entry ProductCode mutations, and year-specific submission destinations need their own replay. Missing historical installer hashes are a separate hold: the first check can report a rebuild without proving bytes changed. ByteDance uses a remote checksum sidecar to skip the binary GET. Keeping that fast path would need to verify the advertised checksum against downloaded bytes before accepting it for reuse. Oracle JDK 25 and 27 fetch a mutable alias while publishing a versioned archive URL, so they also remain unchanged.

Run from the repository root:

```powershell
$path = "$PWD/Sandbox/Evidence/direct-tracking/hash"
$p = New-PesterContainer -Path ./Conformance/task-migrations/direct-hash/Replay.Tests.ps1 -Data @{ EvidencePath = $path }
Invoke-Pester -Container $p
./Conformance/task-migrations/direct-hash/Report.ps1
```

Replay compares actual task scripts against a pinned revision with synthetic installer bytes, mocked version reads and local reference manifests. It captures candidate and persisted values, then compares outgoing YAML for rebuilds and version changes. The report includes applied tasks and held direct validators, including the Oracle alias cases. It omits other validator families and comparison-only scripts.
