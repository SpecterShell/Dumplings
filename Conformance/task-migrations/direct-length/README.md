# Direct length replay

From the repository root, run `Invoke-Pester ./Conformance/task-migrations/direct-length/Replay.Tests.ps1` with PowerShell 7.4 or later, the project's PowerShell dependencies and 7z. By default the test runs the migrated scripts, checks their release values and tracking decisions, and keeps all writes in `TestDrive`. It reuses the tracked-batch payload builder. Source responses, binary reader results, and signer observations are fixtures. Tracking, ZIP extraction, state writes, and dry manifest generation run against the real runtime.

Pass `OriginalsPath` to compare against a directory of pre-migration scripts laid out as `<package>/Script.ps1`. Pass `EvidencePath` only if you want to export JSON. The combined migration snapshot can be replayed with:

```powershell
$replay = New-PesterContainer -Path ./Conformance/task-migrations/direct-length/Replay.Tests.ps1 -Data @{
  OriginalsPath = './Sandbox/Evidence/direct-tracking/originals'
}
Invoke-Pester -Container $replay
```

The first migrated check must download, hash and read the installer even if the legacy length matches. A matching hash, version and URL normally writes a tracking baseline without publishing. That write can include the signer observation made during verification. Later checks can skip downloading when HEAD matches verified tracking evidence. Missing or unusable length evidence requires verification, and a same-length byte change can still escape a fast check. New and forced checks download directly. Normal probes use HEAD with the standard GET fallback on 405 or 501. The old scripts used PowerShell web requests and supplied no explicit headers, user agent or proxy. The new transport uses tracker defaults and records length from the download response, not the probe.

Matching bytes at a changed URL can write and notify without submitting. Same-version changed bytes take the rebuild path without setting `IgnorePRCheck`. Lower versions still enter the normal submission path through `AllowRollback` when tracking verifies them. Paired replay compares release candidate fields, outgoing state, persisted state and dry manifest hashes. Tracking fields differ by design, and signer state can differ when only one route verifies bytes. Rendered messages are captured but may differ with the new diagnostics. No live endpoints, real installer fixtures, upstream PR history, or live submissions are exercised.

Slovak eIDKlient stays unchanged. Its two lengths must both change before it acts, and it reads only the x86 MSI into `RealVersion` while leaving `Version` empty. The standard tracker requires a nonempty package version and agreement across tracked artifacts. A migration needs a confirmed package-version source and an explicit decision about the staged-rollout guard.
