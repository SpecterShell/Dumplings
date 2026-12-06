# Native plugin type-table audit

The original 22 PackageModule adapters in this matrix and the separately verified InstallAware adapter opt in to `PrivateData.NativeParser.ShareDefaultTypeTable`. Each imported adapter module shares one default PowerShell type table across its descriptors. Probe, inspect, and expand still run in separate disposable runspaces. The opt-in has no effect on the default parser route.

The audit pairs a production stage with a copy that differs only in the 22 manifest flags. Each case verifies the fixture SHA-256, runs three probe/inspect passes in a fresh PowerShell process, and probes unrelated input once. The observer counts live table identities through weak references after full GC and records completed pipeline and runspace disposals. A separate extraction check compares relative path, file length, and SHA-256. The comparison covers all inspection metadata and normalizes only generated temporary GUID directories in path fields. It keeps the remainder of each path and preserves typed dictionary keys in metadata.

All 34 cases matched. After probe and inspect, the controls retained six or seven distinct tables per case; each opted-in adapter retained one. That count stayed at one after extraction. The 33 extraction cases produced 45 byte-identical files.

| Families | Fixture routes in the audit |
| --- | --- |
| ActualInstaller, AKInstaller, AstrumInstallWizard, ChromiumSetup | CAB and ZIP; RC4 and nested MSI; legacy and modern Astrum; mini-installer, Updater, and Omaha |
| CreateInstall, DellUpdatePackage, DeployMaster, DotNetInstaller, IExpress | Balabolka; historical ZIP/MSI and 7z DUP; classic and modern DeployMaster; packaged MSI sample; NetMon |
| Install4j, InstallAnywhere, InstallBuilder, InstallForge | 3.2.5 and 9.0.7; FlowJo; 3.6.0 and 8.2.0; controlled 1.6.1 and historical CAB |
| InstallMate, Kachina, MicaSetup, PaquetBuilder, QSetup | TIZ1; AkashaNavigator; managed WPF resources; classic EXE and MSI; QSetup 12 |
| SevenZipSfx, TigerSetup, WinRarSfx, ZeroInstall | Firefox SFX; TigerSetup 0.14.0; RAR4 and RAR5; DeepL |

**InstallAware:** The separate [Maestro 38.05.60 regression](../../Modules/Dumplings.Plugins/Tests/Installers/InstallAware.Tests.ps1) pins a genuine project-bearing installer. In fresh staged processes, three successful probes, three inspections and one extraction retained seven distinct type tables before sharing and one afterward. All seven pipelines and private runspaces were disposed in each arm. The inspection JSON was byte-identical and the 606,500-byte `mia.lib` matched the test's SHA-256. The adapter now opts in. Earlier controls covered a rejected generic 7z overlay and a hand-assembled `.mia` project; neither is counted as a real fixture.

Import resolves the declared preload paths. Creating the first descriptor eagerly initializes the opted-in adapter's table, so a host that constructs all descriptors pays for one table per module even if some families never run. Neither step loads the parser or unpacks its payload. Some callbacks do more work than their names suggest. Several inspections unpack a child to read PE or MSI evidence, and InstallAware's probe enumerates the archive through its inspection API. Astrum 1.80 is probe/inspect only in this matrix. Modern Astrum covers extraction. TigerSetup uses `-MaximumBytes` for expansion.

Run [NativePluginTypeTable.Tests.ps1](NativePluginTypeTable.Tests.ps1) for the forwarding and ownership regression check. The family stage suites also compare real native outputs to the registry. Local audit data lives under `Sandbox/Evidence/parser-plugin-type-tables`, including pinned fixture paths, per-case weak-reference traces, payload hashes, and the stage-pair comparison. This test measures table identity retention, not overall process memory or every supported format revision. No installer or extracted program was run.
