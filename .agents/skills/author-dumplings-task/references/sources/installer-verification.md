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

## 3. Implementation & test references

- Verifier: `Modules/Dumplings.Plugins/Plugins/Network.InstallerTracking/Libraries/Infrastructure/InstallerVerification.psm1`
- Task registration & enforcement: `TaskEffects.psm1` (`Register-DumplingsInstallerVerification`), `TaskUpdate.psm1` (`Complete-DumplingsTaskUpdate`), and `WinGetManifestUpdate.psm1`
- Tests: `Modules/Dumplings.Plugins/Tests/Tasks/InstallerVerification.Tests.ps1` and `InstallerVerification.Workflow.Tests.ps1`
