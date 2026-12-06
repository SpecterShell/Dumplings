# Temporary file and archive functions

## Partial installer metadata

Follow [bounded installer reads](../../analyze-winget-installer/references/workflows/partial-reads.md) for parser budgets, range transport, and the `Status`/`Metadata` contract. A partial read is never a complete installer cache entry or hash/signature evidence.

## Temporary files and archives

`Installer.Toolkit` supplies these helpers in `Libraries/Infrastructure/FileSystem.psm1`. They use the existing Core `$DumplingsCache` directory when available, otherwise the system temp directory. The location does not register ownership. Core removes its run cache at shutdown; a PackageTask artifact owner handles its registered files. Standalone callers must clean up what they create.

### `Get-TempFile`

- **Owner:** `Plugins/Installer.Toolkit/Libraries/Infrastructure/FileSystem.psm1`.
- **Schema:** `Get-TempFile [<Invoke-WebRequest arguments>]`. The helper supplies `-OutFile`; do not pass it or use `-PassThru` when you need only the path.
- **Pipeline:** No pipeline parameter. The helper forwards arguments using `@args`.
- **Returns:** A path string for a new file (never a response or a `FileInfo`).
- **Use:** Download one file with the normal web-request client. Each call creates a new path; handle reuse in the caller or task owner.
- **Example:**

```powershell
[string]$InstallerFile = Get-TempFile -Uri $InstallerUrl
```

- **Notes:** For PackageTask registration, reuse, and signature evidence, follow [the task installer cache reference](../../author-dumplings-task/references/task/state-version-cache.md). Assigning an owned path to `$Context.InstallerFiles` transfers cleanup responsibility; do not register a file you need to retain. A standalone caller removes the returned file. If you need deterministic cleanup after a failed download outside Core, allocate and own the destination yourself: the helper can fail after creating a file but before returning its path.

### `New-TempFile`

- **Owner:** `Plugins/Installer.Toolkit/Libraries/Infrastructure/FileSystem.psm1`.
- **Schema:** `New-TempFile`.
- **Pipeline:** None.
- **Returns:** A path string for a newly created empty file.
- **Use:** Reserve a path for an API export or another operation that requires a destination file.
- **Example:**

```powershell
$OutputPath = New-TempFile
```

- **Notes:** The caller owns the file and removes it in `finally` unless registered with task-owned storage.

### `New-TempFolder`

- **Owner:** `Plugins/Installer.Toolkit/Libraries/Infrastructure/FileSystem.psm1`.
- **Schema:** `New-TempFolder`.
- **Pipeline:** None.
- **Returns:** A path string for a newly created directory.
- **Use:** Isolate extraction or generated intermediate files.
- **Example:**

```powershell
$ExtractedPath = New-TempFolder
```

- **Notes:** Remove caller-owned directories recursively in `finally`.

### `Expand-TempArchive`

- **Owner:** `Plugins/Installer.Toolkit/Libraries/Infrastructure/FileSystem.psm1`.
- **Schema:** `Expand-TempArchive [-Path] <string> [-Name <string>] [-CollisionAction <Prompt|Error|Skip|Overwrite|Rename>] [-MaximumExpandedBytes <long>]`. `RelativeFilePath` is an alias for `Name`.
- **Pipeline:** Accepts the archive path by value.
- **Returns:** One destination path string per archive (excludes the extracted file paths).
- **Use:** Extract a ZIP into a fresh temporary directory via the shared archive layer. The wrapper delegates format recognition to `Get-InstallerArchive`; it is not an embedded installer decoder.
- **Example:**

```powershell
[string]$ExtractedPath = Expand-TempArchive -Path $ArchivePath -Name '*.msi' -CollisionAction Error
Get-ChildItem -LiteralPath $ExtractedPath -File -Recurse
```

- **Notes:** `Name` defaults to `*`. A specific selector with no match throws. The default collision action is `Prompt`, so choose a noninteractive action for tasks. The aggregate limit defaults to 2 GiB. The helper disposes its archive and attempts to remove the directory on failure. On success the caller removes it.

### Explicit archive ownership

`Get-InstallerArchive -Path <string>` or `-Stream <Stream>` returns a disposable archive. The stream form requires a caller-owned seekable stream and leaves it open. `Open-InstallerArchiveRange` returns a context that owns its archive and both streams; call `Close-InstallerArchiveRange -Context $Context` in `finally`.

`Export-InstallerArchiveSelection -Archive <object> -DestinationPath <string>` accepts the same `-Name`, `-CollisionAction`, and `-MaximumExpandedBytes` options plus `-MaximumEntries`. It returns one result with `Files` (the written `FileInfo` objects), `ExpandedBytes`, and `EntryCount` (matched files, including collision skips). It does not dispose the caller's archive or roll back earlier outputs. These commands are in `Libraries/Infrastructure/Archive.psm1` under the Toolkit owner.
