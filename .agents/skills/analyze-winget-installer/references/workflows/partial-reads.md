# Read bounded installer metadata

Use a partial read when you know the family or the exact nested member and need selected static fields. For an unknown installer, start with [installer analysis](installer-analysis.md). A partial result cannot confirm an outer family or replace a full installer check.

## Bound the read

Select the owners through [Load Dumplings plugins](../../../use-dumplings-functions/references/plugin-loading.md). For a caller-owned readable, seekable stream, use a documented stream reader or `Invoke-InstallerFamilyOperation -Operation InspectPartial` with an explicit family that declares the operation. The registry skips the full probe for this call. The reader leaves a borrowed stream open and restores its position. The creator closes the stream. A nested view passed to a synchronous callback is valid only during that callback. Return detached evidence.

Set `Offset` and `Length` where supported for an already identified member. These define member boundaries; set the reader's logical byte budget separately from the HTTP request, response-byte, and elapsed-time limits. Where extraction is involved, also check the selected output, decoded work, and temporary spool limits. A compressed member can require decoding an earlier prefix or its entire compressed stream even when only a few metadata bytes are needed.

For a known direct MSI, this example uses a caller-owned HTTP range stream from `WinGet.Download` and a logical budget for `Installer.MSI`:

```powershell
$Stream = New-WinGetHttpRangeStream -Uri $InstallerUrl -MaxRequests 64 -MaxBytes 16MB -TimeoutSec 30 -RecordRanges
try {
  $Read = Get-MsiPartialInspection -Stream $Stream -MaximumReadBytes 8MB -IncludeSummaryInformation
  if ($Read.Status -ceq 'Complete') { $Read.Metadata.Properties }
  else { $Read | Select-Object Status, Reason, Diagnostic, UnavailableFields }
  $Stream | Select-Object RequestsUsed, ResponseBytesRead, CompletedRanges
} finally { $Stream.Dispose() }
```

A range stream pins a strong ETag and expected length. If the server will not honor the required ranges or the validator changes, record the failure and stop that read. Do not silently switch to a whole-file download. Keep range streams out of the complete-file cache.

## Use the result

Read `Status`, `Reason`, and `Diagnostic` before projecting fields. A complete grouped response accounts for all requested groups through `RequestedFields` and `ObtainedFields`. An incomplete grouped response lists the unavailable groups and returns no metadata. A completed group may still omit an optional field, such as an MSI UpgradeCode. Report the absence; do not invent a value. With registry dispatch, read the grouped response under `Result` and keep the outer `Applicability` indeterminate.

Record logical `BytesRead` separately from transport `RequestsUsed` and `ResponseBytesRead`. A cache hit may spend no transport bytes, while a short logical read can fetch a whole aligned block. `CompletedRanges` supplies offsets and lengths for completed requests only, excluding bytes from failed bodies. Save the result and counters in [transient evidence](evidence.md) without tokens or unredacted signed URLs.

## Keep integrity checks separate

Partial MSI properties describe the selected base database. An MSIX `SignatureSha256` from a partial read hashes the signature part only. Neither proves the whole installer SHA-256, validates an Authenticode signature, or establishes installed state. A supplied whole-file hash cannot authenticate ranges that were never read. A nested MSI's properties do not prove the identity of its outer wrapper.

Use the complete artifact for whole-file hash or signature verification. The opt-in `WinGet.Analysis.Partial` service accepts a selected family registry and source. Remote and nested results are evidence only. Direct MSI/WiX identity fields or the direct MSIX/AppX signature-part hash can qualify for projection only from a local whole-source read whose installer hash the service checks. Continue to review updater diagnostics and existing ARP evidence. The service never makes an implicit full download.

Check the selected family's `PartialInspection` declaration before calling the registry. Use the [MSI database workflow](../families/msi-wix/managed-database.md) for table reads, transforms, or patch evidence.
