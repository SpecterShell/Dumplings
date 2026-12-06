# InstallAnywhere parser internals

This reference supports parser implementation and review. For installer analysis and manifest authoring, use the [InstallAnywhere workflow](../../families/installanywhere/workflow.md).

Read [binary notation](../../parser-development/binary-notation.md), [parser contracts](../../parser-development/contracts.md), and [performance guidance](../../parser-development/performance.md) before changing the parser.

## Supported formats and variants

The reader covers embedded ZIPs with structured InstallAnywhere project XML, either directly in the outer archive or inside `InstallerData/Execute.zip`. The `install-anywhere` registry family exposes probe, inspection, and outer-archive extraction. It declares no partial operation.

## Binary structure

The supported InstallAnywhere layout is a native launcher followed by a self-contained standard ZIP range. Installer logic may be nested in another ZIP entry.

```text
native PE launcher
`-- embedded ZIP range
    +-- local-file records
    +-- central directory
    +-- EOCD                         establishes archive start/end
    +-- InstallerData/Execute.zip   optional nested ZIP
    |   `-- InstallScript.iap_xml
    +-- InstallerData/IAClasses.zip
    `-- InstallerData/.../Resource1.zip and payloads
```

Dumplings derives the embedded ZIP base from the end-of-central-directory and central-directory offset while ignoring any earlier `PK` local header. It reads `InstallScript.iap_xml` as UTF-8 serialized project data. It does not deserialize Java objects or load installer classes.

```text
InstallScript.iap_xml
+-- com.zerog.ia.installer.Installer
|   +-- supportsSilentUI / supportsConsoleUI
|   +-- responseFileEnabled
|   +-- installDir -> Windows magic-folder object + relative expression
|   `-- instanceDefinition -> enableInstanceManagement
+-- com.zerog.ia.installer.util.InstallerInfoData
|   +-- productName / productVersion / vendorName
|   +-- productID -> com.zerog.registry.UUID
|   `-- upgradeCode -> com.zerog.registry.UUID
+-- com.zerog.ia.installer.actions.InstallUninstaller
|   `-- shouldUninstall / destinationName / execLevel
`-- com.zerog.ia.installer.actions.SpeedRegistry
    `-- repeated SpeedRegistryData
        +-- keyPath
        +-- dataType
        `-- data
```

The InstallAnywhere runtime creates the built-in Windows uninstall subkey from `productName`, optionally suffixed for instance-managed installations. It writes the project UUID as the ARP value named `ProductID`; that UUID is not the WinGet `ProductCode`. The runtime initially targets HKLM and can fall back to HKCU, so the exact scope remains runtime evidence unless an explicit uninstall write fixes the hive.

## Detection invariants

Archive discovery requires a validated embedded ZIP range with `InstallerData/Execute.zip`, `InstallerData/IAClasses.zip`, or a path ending in `InstallScript.iap_xml`. The family probe goes further: `Get-InstallAnywhereInfo` must read project XML containing `InstallerInfoData`. Archive marker names alone are insufficient.

## Metadata projection

The inspector reports declared product, publisher and UI flags, registry writes and association evidence. It prefers a single explicit uninstall key for `ProductCode`, otherwise it can project the product name for an enabled built-in uninstaller without instance management. Scope is set only when explicit uninstall writes identify one hive. These are authored records and do not prove that the actions run. `ProjectProductId` retains the project UUID separately.

The inspector projects actions, rules, payload references, shortcuts and launchers. `Get-InstallAnywhereActionEligibility` evaluates each serialized Boolean rule expression against an explicit platform name. It handles `PlatformChk` include/exclude patterns; target-state predicates and unknown rule IDs remain `Unknown` unless other operands settle the expression. Eligibility is separate from the reported ARP and association evidence.

## Bounds and malformed input

Archive discovery skips ranges above 2 GiB. The nested `Execute.zip` and selected project XML entry each have a 256 MiB cap. Rule expressions are limited to 256 tokens and 32 nesting levels. `Expand-InstallAnywhereInstaller` applies safe destination and collision handling with a default 16 GiB aggregate expanded output limit.

## Performance considerations

Inspection discovers the archive and decodes the project once per analysis context. The nested project reader makes only the selected `Execute.zip` entry seekable and disposes it after reading the XML. Extraction returns `FileInfo` objects for the selected outer entries and does not recursively unpack nested ZIPs.

## Known gaps

Custom Java actions, runtime state and platform rule types other than `PlatformChk` are not evaluated. Silent and response-file flags describe the project, and the action graph describes what is authored. Neither establishes unattended success or the final uninstall registration.

## Implementation mapping

`Modules/Dumplings.Plugins/Plugins/Installer.InstallAnywhere/Installer.InstallAnywhere.psd1` maps the family operations to `Libraries/Installers/InstallAnywhere.psm1`. The shared archive and Boolean-expression helpers are in `Installer.Toolkit/Libraries/Infrastructure/Archive.psm1` and `InstallerEvidence.psm1`.

## Representative fixtures

`InstallAnywhere.Tests.ps1` checks nested project parsing, one analysis context, rule precedence and unknown target-state predicates. Its optional cached FlowJo 10 fixture checks the built-in uninstall key and structured registry and action evidence. It does not cover every launcher or Java action.

## Source references

Use the source references in the mapped module headers and its focused tests. Add upstream references here when new behavior is grounded.
