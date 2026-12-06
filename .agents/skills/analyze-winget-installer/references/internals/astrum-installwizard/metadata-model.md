# Astrum InstallWizard metadata model

See the [family overview](overview.md) for supported formats and source references.

The compiled configuration is an ordered operation model (distinct from a flat property bag). Parser output preserves the record family, action code, timing, condition, variable sources, and raw evidence needed to distinguish guaranteed installed state from runtime-dependent behavior.

## Binary structure

### Resource files

Builder Resource files are catalogued as normal file records whose destination starts with `<ResourceDir>\`. The setup decompresses these records before the ordinary installation phase so interactive actions can execute prerequisites or open documents from the resource directory. `PayloadCatalog` retains every record, `ResourceFiles` selects these early payloads, and default extraction places them under `_destinations\ResourceDir`. The builder also adds internal records such as `<ResourceDir>\installer\*_tmp.exe`. Callers must distinguish these from a user-authored resource by path and installation-item evidence. This route is separate from the additional observed 2.x post-interactive table described above.

## Metadata projection

### Identity

Legacy identity framing stores application name, application version, company, install path, URLs, icon, and uninstaller values in one fixed string sequence. Modern2 prefixes that sequence with a bounded runtime word and duplicate internal application/company names, then separates install icon, language strings, default language, generated-uninstaller path, and command.

`DisplayName`, `DisplayVersion`, and `Publisher` prefer one visible unconditional resolved ARP row. They fall back to application identity only when the corresponding ARP value is absent. `ProductCode` never falls back: it is emitted only from a resolved uninstall-key leaf.

### Operation families

The catalog stores source-backed enum names for text, file, interactive, timing, and condition codes. Consumers should use `OperationName`, `ActionName`, `TimingName`, and `OperatorName` and retain numeric codes for forward compatibility.

Text actions add, append, insert, delete, or replace text. File actions copy, delete, move, rename, create directories, or remove directories. Interactive actions execute programs, open documents or sites, explore folders, show messages, terminate installation, ask questions, collect text, or assign variables. Action timing spans startup, each standard dialog boundary, post-installation, and shutdown.

Interactive action `0` executes a program and action `6` executes and waits. Both become `ExecutedPayloads`. The parser does not assume a child is silent, owns ARP, or receives the outer command line.

### Conditions

Conditions retain operating-system masks and bounded terms. Term operators cover equality, inequality, ordering, containment, and binary-and behavior. Static consumers may identify literal conditions but should not collapse a registry-, file-, dialog-, timer-, or DLL-backed term into a Boolean from the analysis machine.

Conditional files and registry writes remain candidate evidence. Extraction may return their physical content, but a manifest-facing ARP entry must be unconditional, visible, and fully resolved.

### Variables

Each custom variable stores name, type code, source code, default value, three source locations, and flags. Known types are Text and Number. Known sources are Registry, INI, Find file location, and Nowhere. Known flags mean Store drive only, Set true if exists, and User visible.

Literal `Nowhere` defaults resolve recursively. Registry source roots use signed values `0x80000000`, `0x80000001`, and `0x80000002` for HKEY_CLASSES_ROOT, HKEY_CURRENT_USER, and HKEY_LOCAL_MACHINE. BreakAlube proves one narrowly defined fallback: an empty Registry/HKEY_CLASSES_ROOT lookup uses its compiled default. Other registry records remain dynamic even when they also carry a default.

Built-in variables include application/company identity, install directory, Program Files, Common Files, Windows, system, temporary, Start Menu, Programs, Startup, and Desktop roots. Conversion to manifest-safe paths uses `%ProgramFiles%`, `%ProgramFiles(x86)%`, `%LOCALAPPDATA%`, `%APPDATA%`, `%WINDIR%`, and related stable tokens without expanding against the analysis host.

### Requirements and options

Modern2 sparse offsets expose CPU speed/vendor/features, memory, Windows platform and version selectors, DirectX, display resolution and bit depth, .NET Framework, Java, wave playback, MIDI, joystick, User Information flags, silent-by-default, no-uninstallation, x64 compliance, require-admin, direct license approval, and prohibit-silent policy.

The Java version is variable length. Fields after it are anchored to its terminator, while end-relative license bytes are anchored to the option block ending. This prevents a longer Java string from shifting silent, uninstall, x64, or elevation flags into unrelated bytes.

Legacy1 and Early2 option tails remain bounded evidence because applying Modern2 offsets would fabricate policy. `AssignedFields`, `AssignedByteCount`, and `UnassignedRanges` show what the parser used without warning merely because unrelated builder settings remain opaque.

### Resources and associations

Builder Resource files use ordinary file records rooted at `<ResourceDir>`. Compiled dialog and image bytes can also occupy otherwise unrouted pre-catalog ranges. These are exportable in raw mode but remain untyped.

Registry writes feed the shared association projector. Literal `Software\Classes` extensions, ProgIDs, commands, icons, and protocol markers become association evidence. Associations created by nested programs, conditional writes, unresolved variables, or first-run application logic remain outside static projection.

### Setup runtime

The setup runtime turns compiled records into target-machine state. Static parsing establishes configured behavior. VM comparison establishes what a specific runtime does when elevation, conditions, dialogs, and external programs participate.

#### Installation phases

Astrum actions can run at process startup, after each standard dialog, after installation, or during shutdown. Silent mode suppresses the interactive dialog sequence but does not erase actions whose timing still executes. Review `InteractiveOperations`, `ExecutedPayloads`, and conditions before treating the outer setup as the sole installer.

File extraction follows installation-item selection and conditions. Registry, shortcut, INI, text, and file operations can occur before or after payload copying. The generated uninstaller is a separate footer-owned member and is written only when uninstallation is enabled and its destination resolves.

#### Silent behavior

Verified 2.x media accepts `/silent` and returns exit code `1` after successful installation. When the selected license dialog has the prohibit-silent flag, `/AcceptLicense` is also required. Controlled Modern2 media refuses bare `/silent` with exit code `0` and leaves no partial state, while `/silent /AcceptLicense` installs fully.

Modern2 skips a compiled User Information dialog during `/silent`. This is confirmed by runtime inspection and VM installation. Early2 retains the builder documentation's interactive-only claim because no equivalent execution evidence exists. For 1.x, only a delimited `/SILENT` token in the native runtime option table establishes switch support, and the success code remains unprojected until validated for that generation.

The observed `/REVERT` token has an independent runtime flag, but its rollback behavior is not established and it is not exposed as a WinGet switch.

#### Scope and elevation

The explicit uninstall hive is primary scope evidence. Requested execution level and resolved destination are fallbacks. HKLM and machine-protected destinations imply machine scope. HKCU and private user roots imply user scope. Mixed or conditional hives produce alternatives and leave a scalar scope unset.

`requireAdministrator` or the compiled `RequireAdmin` option proves `ElevationRequirement: elevationRequired`. An `asInvoker` manifest does not prove that machine installation is usable unelevated. Controlled Modern2 media targeting HKLM and `%ProgramFiles(x86)%` refuses unelevated `/silent` with exit code `0` and no partial state, but installs when the caller is already elevated. The parser therefore reports caller elevation as required for structurally proven machine-protected writes and emits `Astrum.Elevation.CallerRequired`.

A require-administrator fixture started unelevated returns exit code `5` without installation. That refusal result is not a success code; successful 2.x installation still uses `1`.

#### Registry view and application architecture

The x64-compliance option selects the native 64-bit registry view and 64-bit Program Files roots on 64-bit Windows even when the setup engine itself is x86. Otherwise the outer PE architecture provides the default view. Controlled x64 media writes its ARP row in the 64-bit view.

Application architecture comes from selected extracted EXE and DLL payloads (never from the setup stub). The parser materializes at most 32 relevant files under a 512 MiB aggregate bound, then reports architecture and native dependency evidence. Mixed payload evidence should remain explicit without forcing the outer architecture onto the manifest.

#### Nested execution

“Execute program” and “Execute program and wait” can launch catalog payloads or external paths. Their command lines, timing, and conditions are returned, but child side effects remain opaque until the child is analyzed independently. A nested driver or prerequisite can own the visible ARP entry even when the Astrum outer setup also has identity metadata.

### Uninstaller and ARP

Astrum does not derive one universal ProductCode from package identity. Apps & Features evidence comes from compiled uninstall registry writes and must be interpreted with normal registry visibility, hive, view, condition, and variable rules.

#### ARP projection

The parser converts compiled registry records to normalized writes, then selects entries below the Windows uninstall paths. A manifest-facing entry must be unconditional, visible, and have a resolved key leaf. Multiple visible candidates or both user and machine hives remain ambiguous.

`ProductCode` is the uninstall-key leaf. `DisplayName`, `DisplayVersion`, `Publisher`, `InstallLocation`, `UninstallString`, `QuietUninstallString`, and `DisplayIcon` come from values on that key. Missing optional fields stay absent. Unresolved values remain on raw `ArpEntries` but are omitted from `AppsAndFeaturesEntries` so WinGet cannot match on a template such as `<DynamicKey>`.

The built-in “hide from Add/Remove Programs” behavior can suppress the key entirely. Controlled Modern2 hidden-ARP media installs files and writes no uninstall key. It does not create a hidden `SystemComponent=1` substitute.

#### Registry roots and views

HKLM establishes machine scope and HKCU establishes user scope. The x64-compliance option selects the 64-bit uninstall view. Ordinary x86 Modern2 media writes WOW6432Node. Registry paths are reported in normalized logical form while `RegistryView` records the physical view.

Dynamic root or key variables prevent deterministic ProductCode projection. Literal Nowhere variables and the verified empty Registry/HKEY_CLASSES_ROOT fallback may resolve. General registry lookups may not use their compiled default without runtime evidence.

#### Generated uninstaller

The generated uninstaller is a standalone GZip member located by its footer offset and size. The extractor prefers a usable ARP command path, then the compiled uninstaller name. A resolvable installed path permits extraction even though live creation still depends on runtime options. Raw extraction preserves otherwise unplaced uninstaller bytes under `_astrum`.

Disabling uninstallation does not necessarily disable custom ARP writes. Controlled media writes a complete visible row whose `UninstallString` points to `Odd Uninstaller.exe`, but the file is never created. The parser retains the truthful registry evidence and emits `Astrum.Uninstall.Disabled` because deleting the row would conceal a matching hazard.

#### Installed-state matrix

| Fixture | Installed behavior | Parser consequence |
| --- | --- | --- |
| normal Modern2 | full 32-bit HKLM ARP, payload and uninstaller, exit `1` | ProductCode and success code are authoritative |
| asInvoker machine | unelevated refusal, exit `0`, no partial state | machine scope and caller elevation required |
| requireAdministrator | unelevated refusal, exit `5`, no partial state | `elevationRequired` |
| x64 compliance | 64-bit HKLM ARP and 64-bit Program Files | 64-bit registry view and resolved location |
| hidden ARP | files installed, no uninstall key | no ProductCode or AppsAndFeaturesEntries |
| no uninstaller | visible ARP but named uninstaller absent | retain ARP and emit risk diagnostic |
| license required | bare silent refuses; `/AcceptLicense` succeeds | add custom license switch |
| User Information | Modern2 silent installation succeeds | keep silent mode for Modern2 |
| BreakAlube | localized concatenated DisplayName and custom icon/path | preserve exact resolved ARP tuple |

Comparison must use the VM installed-state transition and ignore ambient hidden registry changes already present in the baseline. The package-owned visible key and its value kinds are the authoritative tuple.

### Runtime phases and operation timing

Astrum actions are organized by timing codes independent of physical table order. The runtime can run an operation at program startup, after each standard wizard page, after installation, or during shutdown. A file or interactive record therefore does not prove that its side effect occurs in every installation: its condition, selected dialogs, earlier variable assignments, and termination actions can change reachability.

The ordinary execution path reads requirements and variables, selects installation-item groups, presents or skips configured dialogs, copies eligible file records, applies registry and file operations, runs post-install interactive actions, then creates the configured uninstaller and completes shutdown actions. Resource-directory files are available before the ordinary copy phase, which is why a nested prerequisite can execute from `<ResourceDir>` before application payload installation.

Interactive action `0` executes a program and action `6` executes a program and waits. The physical payload can be a catalog record, a resource file, or an external path. Static analysis reports both as nested execution evidence but does not assume the child accepts Astrum's `/silent` switch. “End installation,” prompts, variable assignment, and external DLL-backed values can alter later control flow and remain VM-validation boundaries when their inputs are not literal.

### Generated uninstaller

Footer offsets `0xA4`/`0xA8` in 1.x and `0xA8`/`0xAC` in 2.x identify a standalone GZip member containing the generated uninstaller. The installer's explicit ARP `UninstallString` determines its installed relative filename. Default extraction emits the uninstaller only when that path resolves below the default installation directory; raw mode otherwise exposes it as `_astrum\uninstaller.exe`.

### ARP, variables, and scope

Apps & Features behavior is represented by explicit compiled registry writes under `Software\Microsoft\Windows\CurrentVersion\Uninstall`. The leaf key is the ProductCode. The parser groups values by hive and key and reads `DisplayName`, `DisplayVersion`, `Publisher`, `InstallLocation`, uninstall commands, icon, URLs, comments, and `SystemComponent`.

Package identity, ARP identity, and generated-uninstaller identity are independent. `ApplicationName` is a fallback display value (never a ProductCode). ProductCode comes only from a resolved uninstall-key leaf. `UninstallerPath` names the generated file, while the registry record supplies the command that owns maintenance behavior. A disabled-uninstaller build can therefore contain a valid ARP command that points to a file the runtime never creates. The parser reports this as risk evidence and preserves the structured ARP row.

Deterministic variables include application and company names, install directory, Program Files, Common Files, Windows, System32, temporary directory, Start menu, Programs, Startup, and Desktop. Each compiled custom-variable record stores `TypeCode`, `SourceCode`, `DefaultValue`, three source locations, and a flags word. Type codes `0` and `1` mean Text and Number. Source codes `0`, `1`, `2`, and `0xFFFFFFFF` mean Registry, INI, Find file location, and Nowhere; option bits `0x01`, `0x02`, and `0x04` mean Store drive only, Set to true if exists, and User visible. Registry root location values observed from paired projects are signed `0x80000000`, `0x80000001`, and `0x80000002` for HKEY_CLASSES_ROOT, HKEY_CURRENT_USER, and HKEY_LOCAL_MACHINE. Builder-defined `Nowhere` variables resolve recursively from their literal default values with cycle and depth limits. The BreakAlube `<MainPath>` record instead selects Registry/HKEY_CLASSES_ROOT with empty key and value locations; live installation proves this empty lookup falls back to the compiled default, so the parser accepts that exact form as deterministic. Other registry, INI, file-search, dialog, timer, or DLL-backed variables remain raw evidence and cause affected manifest-facing fields to be omitted. The manifest-safe install path resolves deterministic custom variables as well, so `DefaultInstallLocation` and dependent ARP values such as `DisplayIcon` complete without staying unresolved.

The explicit ARP hive is primary scope evidence. Requested execution level and resolved destination provide fallback evidence. The x64-compliance option selects the 64-bit registry view on 64-bit Windows. Otherwise the outer runtime's PE architecture supplies the registry-view default. Installed application architecture is analyzed from up to 32 selectively extracted EXE and DLL payload files under a 512 MiB aggregate bound.

Registry conditions and unresolved variables can produce several candidate ARP rows. Only unconditional visible rows with resolved key identity become manifest-facing entries. A builder option that suppresses Add/Remove Programs registration can omit the key entirely; controlled hidden-ARP media confirms that this route does not create a hidden `SystemComponent=1` row as a substitute.

### Switches and process result

Astrum 2.x builder help documents `/silent` for unattended installation, `/AcceptLicense` for configurations that require command-line license acceptance, and process exit code `1` for success. The parser suggests `/silent` and success code `1` for 2.x unless the generation keeps the documented User Information blocking claim. Controlled VM installations of 2.29.50 builds prove the modern runtime skips a compiled User Information dialog under `/silent` and completes with exit code `1` and full ARP registration, so `Modern2` media keeps silent support with an informational `Astrum.Silent.UserInformationDialogIgnored` diagnostic; `Early2` retains the documented interactive-only claim pending VM evidence. A selected license dialog plus the prohibit-silent flag adds `/AcceptLicense` as a custom switch; VM evidence confirms bare `/silent` refuses such media with exit code `0` and no partial installation. The separate direct-approval and silent-by-default flags are returned as `Modern2` configuration evidence.

The 2.29.50 installed-state matrix also establishes the surrounding behavior: as-invoker media with compiled HKLM writes refuses unelevated with exit code `0` and no partial state, `requireAdministrator` media refuses unelevated with exit code `5`, hidden-ARP media writes no uninstall key at all, and disabled-uninstaller media writes the complete ARP entry while never creating the generated uninstaller file its `UninstallString` names.

These refusal codes are not success codes. They describe launch contexts in which installation does not occur. Only the documented and live-verified exit code `1` belongs in `InstallerSuccessCodes` for the supported 2.x route.

The legacy native runtime keeps accepted command-line options inside its PE image outside the appended Astrum configuration. The parser searches only bytes before the PE overlay and accepts an option when both boundaries are NUL, ASCII whitespace, or a quote, preventing application payload text and longer identifiers from becoming switch evidence.

```text
native PE runtime option table
+-- NUL or ASCII whitespace
+-- "/SILENT" ASCII
+-- NUL or ASCII whitespace
+-- optional adjacent options such as "/NOREMOVE"
`-- PE overlay boundary; searching stops here
```

The archived version history records that silent installation was added in Astrum 1.22. Distributed 1.x media does not carry a separate structured builder subversion, and its application version cannot safely be treated as builder identity. Tested 1.80 and 1.95.5 runtimes contain a NUL or whitespace-delimited `/SILENT` token in the native PE image before the Astrum overlay, and the cross-generation audit extends that to every archived 1.x builder installer from 1.80 through 1.95.5, including all Wayback captures. The parser treats that bounded option-table token as direct switch support, projects `/silent`, and continues to withhold 1.x success-code suggestions because the 2.x exit-code documentation is not generation-independent. If the exact token is absent, `Astrum.Silent.LegacyRuntimeVersionRequired` preserves the unresolved state.

Runtime decompilation of a 2.29.50 setup stub confirms the mechanism behind the runtime option table: the initializer parses `GetCommandLineA` into tokens and sets adjacent internal flags for `/SILENT` and `/ACCEPTLICENSE`, and every dialog-creation call site in the installation flow is gated on the silent flag, which is why a compiled User Information dialog does not block `/silent` on modern media. The same option table also contains an undocumented `/REVERT` token with a separate internal flag. Its rollback semantics are unproven, so the parser observes but does not expose it.
