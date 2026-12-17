# Detached Checksum and Signature Verification

Use `InstallerVerification` (`Network.InstallerTracking`) when an upstream release publishes detached checksum sidecars (`.sha256`, `.sha384`, `.sha512`, `SHA256SUMS`, API `sha256:` digests, SRI hashes, or Base64 digests such as Electron-Builder `latest.yml`) or detached cryptographic signatures (OpenPGP `.asc`/`.sig`/`.gpg` and clearsigned checksum files, Minisign `.minisig` / Tauri signatures, or keyed PEM public-key signatures such as Cosign `--key`).

Verification runs **before** adopting candidate state, writing `State.yaml`/`Log_*.yaml`, sending release notifications, running `ReadVersion`, or submitting manifests.

## 1. Pin static trust roots in `Config.yaml`

Define immutable trust roots and default mode under `InstallerVerification` in the task's `Config.yaml`:

```yaml
Type: PackageTask
WinGetIdentifier: Vendor.Package
Skip: false
InstallerVerification:
  Mode: Enforce # Enforce (default) or Warn
  TrustRoots:
    pgp-release:
      Type: OpenPGP
      KeyringPath: keys/release.asc # task-local file (containment-validated)
      PrimaryFingerprints:
      - 0123456789ABCDEF0123456789ABCDEF01234567
      # Optional: SigningKeyFingerprints for pinned subkeys
    minisign-release:
      Type: Minisign
      PublicKey: RWQf6LRCGA9i53mlYecO4IzT51TGPpvWucNSCh1CBM0QTaLn73Y7GFO3
      # Optional: AllowLegacyEd: false (default; ED prehashed BLAKE2b-512 is preferred)
    cosign-release:
      Type: PublicKey
      Algorithm: EcdsaP256Sha256 # EcdsaP256Sha256, EcdsaP384Sha384, EcdsaP521Sha512, RsaPssSha256, RsaPkcs1Sha256
      PublicKeyPath: keys/cosign.pub
```

- Static `Mode: Enforce` and required verification stages cannot be downgraded at runtime by task scripts.
- Commit keyrings and public keys inside the task directory (for example `Tasks/Vendor.Package/keys/`). Paths are containment-validated against traversal and symlinks.

## 2. Register per-installer obligations in `Script.ps1`

Register each installer's checksum or signature obligation with `Register-DumplingsInstallerVerification` before calling `Complete-DumplingsTaskUpdate`:

```powershell
$InstallerUrl = "https://github.com/vendor/app/releases/download/v$Version/app-$Version-x64.exe"
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $InstallerUrl
}

Register-DumplingsInstallerVerification -Context $Context `
  -InstallerUrl $InstallerUrl `
  -ChecksumUrl "https://github.com/vendor/app/releases/download/v$Version/SHA256SUMS.txt" `
  -ChecksumSignatureUrl "https://github.com/vendor/app/releases/download/v$Version/SHA256SUMS.txt.asc" `
  -ChecksumTrustRoot 'pgp-release' `
  -RequireFilenameMatch
```

Common parameters on `Register-DumplingsInstallerVerification`:

| Parameter | Purpose |
| --- | --- |
| `-InstallerUrl` | Exact installer URL the obligation binds to. |
| `-ExpectedHash`, `-ChecksumAlgorithm`, `-ChecksumFormat` | Direct digest from an upstream API (`Auto`, `Base64`, or `Bare`; `SHA256`, `SHA384`, `SHA512`). |
| `-ChecksumUrl`, `-ChecksumText`, `-ChecksumFileName`, `-RequireFilenameMatch` | Remote sidecar or inline checksum text (GNU/BSD/JSON/bare formats). |
| `-ChecksumSignatureUrl`, `-ChecksumSignatureText`, `-ChecksumClearsigned`, `-ChecksumTrustRoot` | Verify the checksum manifest itself with a pinned trust root before trusting its hashes. |
| `-SignatureUrl`, `-SignatureText`, `-SignaturePath`, `-SignatureTrustRoot` | Direct detached signature over the installer bytes (`.asc`/`.sig`/`.minisig`/PEM). |
| `-ExpectedVersion` | Optional version check for structured signed comments (such as Minisign trusted comments). |
| `-Headers`, `-AllowHttpSignedSidecar` | Optional HTTP headers or explicit opt-in for plain-HTTP signed sidecars (unsigned HTTP checksums are rejected). |
| `-Mode` | `Enforce` or `Warn` (cannot weaken a static `Config.yaml` `Enforce` policy). |

For versionless tracked tasks using `Get-DumplingsTaskUpdate -InstallerTracking`, you may either call `Register-DumplingsInstallerVerification` before `Get-DumplingsTaskUpdate` or pass a flat `Verification` dictionary inside `-InstallerTracking` (globally or per `Installers[]` override), using the same flat keys (`ExpectedHash`, `ChecksumAlgorithm`, `ChecksumUrl`, `SignatureUrl`, `Mode`, etc.):

```powershell
$Sha256Sum = (Invoke-RestMethod -Uri "${InstallerUrl}.sha256sum").Split()[0].ToUpperInvariant()
$Update = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator      = 'Value'
  ValidatorValue = $Sha256Sum
  Verification   = [ordered]@{
    ExpectedHash      = $Sha256Sum
    ChecksumAlgorithm = 'SHA256'
    Mode              = 'Enforce'
  }
  ReadVersion    = { param($Path, $Installer) Read-ProductVersionFromExe -Path $Path }
}
```

When paired with `Validator = 'Value'` and `Mode = 'Enforce'` during a legacy snapshot migration whose downloaded bytes match the prior SHA-256 (`ConfirmedSameBytes`), a matching SHA-256 `ValidatorValue` caches immediately so subsequent unchanged polls skip downloading the installer while still fetching the checksum sidecar.

For ordinary versioned tasks whose upstream API or mirror publishes a `.sha256` sidecar or inline digest (such as `JetBrains.*` `checksumLink`, `JetBrains.Junie` `sha256`, or `KDE.*` `${InstallerUrl}.sha256`), **do not** manually fetch `.sha256` text and assign `$Installer['InstallerSha256']` without verifying the bytes. Instead, call `Register-DumplingsInstallerVerification` right after building `$Context.CurrentState.Installer`:

```powershell
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.downloads.windows.link
}
Register-DumplingsInstallerVerification -Context $Context `
  -InstallerUrl $Object1.downloads.windows.link `
  -ChecksumUrl $Object1.downloads.windows.checksumLink
```

- No extra checksum or installer download requests happen on `Unchanged` polls (only normal upstream discovery runs).
- On an accepted update, `Complete-DumplingsTaskUpdate` downloads each registered installer once (or reuses an already-downloaded file in `$Context.InstallerFiles`, such as `JetBrains.Toolbox` / `JetBrains.LicenseService`), verifies its SHA-256 against the sidecar in `Enforce` mode, automatically stamps the verified `InstallerSha256` onto the snapshot, and passes the cached file to `Update-WinGetManifest` with no second download.

For dual-identity `ResolveInstallerUrl` tasks (such as `Oracle.JDK.25` / `Oracle.JDK.27`), attach destination verification via the resolver's returned dictionary (`Verification = @{ ExpectedHash = $ArchiveSha256; ChecksumAlgorithm = 'SHA256'; Mode = 'Enforce' }`). Only set `ReuseProbeOnMatchingDestinationChecksum = $true` when `ExpectedHash` is an exact 64-hex SHA-256 fetched independently from the destination's own checksum endpoint (never copied from the probe URL's checksum). `Complete-DumplingsTaskUpdate` automatically replaces `$Context.InstallerVerifications` with the authoritative submitted-URL obligations so satisfied probe registrations never block downstream manifest generation.

## 3. Implementation & test references

- Verifier: `Modules/Dumplings.Plugins/Plugins/Network.InstallerTracking/Libraries/Infrastructure/InstallerVerification.psm1`
- Task registration & enforcement: `TaskEffects.psm1` (`Register-DumplingsInstallerVerification`), `TaskUpdate.psm1` (`Complete-DumplingsTaskUpdate`), and `WinGetManifestUpdate.psm1`
- Tests: `Modules/Dumplings.Plugins/Tests/Tasks/InstallerVerification.Tests.ps1` and `InstallerVerification.Workflow.Tests.ps1`
