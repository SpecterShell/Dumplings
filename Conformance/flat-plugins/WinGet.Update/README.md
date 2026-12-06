# Injecting services into WinGet.Update

`Update-WinGetManifest -Services $context.Services` accepts optional runspace-local bindings from the plugin runtime. Pass the usual manifest and installer arguments to the staged `WinGet.Update` command. Omitting `-Services` preserves the checkout and submission paths. Injecting services does not change the dependencies listed in the owner descriptor.

| Capability | Commands |
| --- | --- |
| `WinGet.Download` | `Invoke-WinGetInstallerDownload -Uri -DestinationPath` |
| `Network.Web` | `Get-WebResponseHeader -Uri -Method -ConnectionTimeoutSeconds` |
| `WinGet.Update.Parser` | `ParseKnown`, `ParseGeneric`, `Analyze` |

Each key is optional. A supplied map must provide all of its listed commands as scriptblocks or command bindings. The updater reads only those keys, so callers can pass their full `Context.Services` map. Create and invoke callbacks in the owning runspace.

The injected downloader uses the existing result fields (`DestinationPath`, `ResponseHeaders`, and, when supplying headers, `FinalUri` and `HttpStatusCode`). It writes to and returns the exact destination the updater allocated. The updater owns that temporary file and removes it on success or failure. It still borrows files supplied in `InstallerFiles` and bypasses downloading on a cache hit. A bound downloader without a bound header reader uses supplied or response release dates and does not fall back to ambient HTTP. When a header reader is bound, the existing HEAD then headers-only GET policy uses that reader.

`ParseKnown` accepts `Path`, `InstallerType`, `Architecture`, and, when present, `Scope` and `CommandLine`. Return one evidence object with `ParserName`, `DetectedInstallerType`, `InputObject`, and `Diagnostics`. `ParseGeneric` accepts `Path`, `Architecture`, `Logger`, and optional `InstallerLocale` and `CommandLine`. Its evidence includes `ParserName`, `InputObject`, `Diagnostics`, `SelectedMsiPath`, and `SelectionMethod`; the last two can be null. Both return static parser evidence, not a final manifest. `Analyze -Path` returns the existing `Get-WinGetInstallerAnalysis` evidence for classification when a declared parser fails. A supplied dispatcher does not retry a different ambient parser. The updater still decides mismatch handling, diagnostic rendering, and which authored fields to refresh. `-SkipInstallerAnalysis` skips parser calls regardless of binding.

The [relocated preset test](../ManifestPresetUpdate.Tests.ps1) binds a dispatcher backed by the staged `installer.family` Burn adapter and a downloader that copies a pinned local installer into scratch. It compares the serialized version, installer, and locale documents against the default cached path. The injected cache hit must bypass downloading. The uncached path must reuse the response's `Last-Modified`, match the parsed product code, and clean up its temporary file. The test also checks that an injected downloader cannot give the updater ownership of a borrowed file.

Prepare the fixture before running Pester. The replay verifies the cached SHA-256 and fails if the file is missing or wrong; it never downloads the installer itself. Run the following from the repository root with the same fixture cache configuration as the replay:

```powershell
. ./Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1
$pin = Import-PowerShellDataFile ./Conformance/flat-plugins/WinGet.Update/ReplayFixture.psd1
Get-DumplingsTestFixture @pin
```
