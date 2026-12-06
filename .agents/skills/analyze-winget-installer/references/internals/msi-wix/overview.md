# MSI and WiX parser internals

This reference supports parser implementation and review. For installer analysis and manifest authoring, use the [MSI and WiX workflow](../../families/msi-wix/workflow.md).

Read [binary notation](../../parser-development/binary-notation.md), [parser contracts](../../parser-development/contracts.md), and [performance guidance](../../parser-development/performance.md) before changing the parser.

## Supported formats and variants

- [CFB and database layout](cfb-database.md): document classes, sectors, streams, and tables.
- [Database writing](database-writing.md): schema and key changes, string-ID widening, code-page conversion, creation and compaction.
- [Transforms and patches](transforms-and-patches.md): MST framing, generation, views, application and bounded MSP sequencing.
- [Builder detection](#builder-detection): WiX, Advanced Installer, InstallShield, and unknown builders.
- [ARP and scope](#arp-and-scope): visible entries, custom ARP, Windows Installer identity, and user context.
- [Condition language](#conditions): grammar, symbol namespaces, three-valued static evaluation, and architecture projection.

The portable reader inspects base MSI databases, including bounded members of larger streams. Separate managed operations inspect MST records and MSP catalogs, root tables and embedded transform summaries. The [copy writers](cfb-database.md#limits-and-gaps) edit a new MSI or apply supported transforms to it. They do not service an installed product.

## Binary structure

[CFB sectors, streams, and database records](cfb-database.md#binary-structure).

## Detection invariants

Validate the [CFB and database relationships](cfb-database.md#parsing-behavior) before projecting installer metadata. Treat an isolated marker as a routing hint and preserve conditional values as unresolved evidence.

## Metadata projection

Project only structured metadata and explicit registry behavior into the shared parser result. Preserve conditional or unknown values as warnings or unresolved fields.

### Builder detection

#### Binary structure

WiX, Advanced Installer, InstallShield, and other builders emit the same Windows Installer database format. Builder identity is therefore table and property evidence; there is no separate file magic.

#### Parsing behavior

Combine summary metadata, authored properties, custom actions, table names, directory conventions, and stable builder-specific records. Treat optional product-name strings as fallback evidence only when stronger structured indicators are absent.

#### Metadata projection

Return builder classification and its supporting evidence separately from the CFB document type. Do not change an otherwise valid manifest installer type when the builder remains inconclusive.

#### Limits and gaps

Preserve `Unknown` when available evidence does not distinguish a builder. Do not reject a valid WiX database merely because one optional marker is absent. Read [MSI static analysis](../../families/msi-wix/analysis.md) for authoring decisions.

### ARP and scope

#### Binary structure

ARP behavior is authored through MSI database properties, registry rows, and standard Windows Installer registration. Installed scope evidence also appears in Windows Installer UserData keys outside the MSI file.

#### Parsing behavior

Inspect `ProductCode`, `UpgradeCode`, `ALLUSERS`, `MSIINSTALLPERUSER`, elevation properties, registry rows, and relevant launch conditions. Identify custom ARP rows that set `SystemComponent=1` on the native MSI entry and expose another uninstall key.

#### Metadata projection

WinGet treats an ARP entry as MSI only when its `WindowsInstaller` value is `1`. Keep native MSI and custom EXE-style entries separate. Determine user versus machine installation from authored properties, conditions, and UserData ownership; the ARP hive alone is insufficient.

#### Limits and gaps

Static MSI properties can be conditional or overridden at runtime. Preserve unresolved scope and visibility evidence for VM validation. Read [scope and elevation](../../families/msi-wix/scope-and-elevation.md) for manifest decisions.

### Conditions

Windows Installer stores conditions as source-like text in database columns and never compiles them into an installer-specific bytecode stream. `LaunchCondition`, action-sequence tables, `Condition`, `Component`, dialog controls, and related tables can evaluate the same language at different installation phases.

#### Condition language

A condition consists of integer literals, quoted strings, symbols, comparisons, Boolean operators, and parentheses. Property and feature/component identifiers are case-sensitive. Environment-variable names are case-insensitive. Missing runtime properties and environment variables behave as empty strings in a complete Windows Installer session.

```text
symbol
+-- PROPERTY             installer property
+-- %NAME                process environment variable
+-- $Component           component action state
+-- ?Component           component installed state
+-- &Feature             feature action state
`-- !Feature             feature installed state

expression
+-- NOT
+-- AND
+-- OR
+-- XOR
+-- EQV
`-- IMP
```

Logical precedence is `NOT`, `AND`, `OR`, `XOR`, `EQV`, then `IMP`, from highest to lowest. Parentheses override this ordering. Arithmetic expressions are not part of the MSI language.

Comparisons support `=`, `<>`, `<`, `>`, `<=`, and `>=`. String comparisons are case-sensitive unless the operator has a `~` prefix. The overloaded `><`, `<<`, and `>>` operators mean contains, starts-with, and ends-with for strings; for integers they mean nonzero bitwise intersection, high-word equality, and low-word equality.

When an integer is compared with a string or property that cannot be converted to an integer, every ordinary comparison is false except `<>`, which is true. MSI does not compare dotted application versions as version objects.

#### Parsing behavior

Dumplings tokenizes the authored text and builds a precedence-aware expression tree. It never translates the expression to a PowerShell scriptblock and never calls native `MsiEvaluateCondition`, because native evaluation would read the parser host's architecture, environment, installation state, and product registration in place of a controlled target scenario.

The evaluator uses three-valued logic. Known values produce `True` or `False`; unavailable runtime state produces `Unknown`. Logical operators still collapse an unknown operand when the other operand proves the result, such as `Unknown AND False` or `Unknown OR True`.

#### Evaluation context

An evaluation context keeps MSI properties, environment variables, component action and installed states, and feature action and installed states in separate namespaces. A property can be known exactly, known only to be present, known absent, or unresolved. Known presence is enough to evaluate `Property`, but `Property >= 601` remains unknown until the value is known.

Architecture projection starts from the Summary template. A launch condition that mentions an architecture symbol can remove a candidate when it evaluates conclusively to `False` in the controlled target context. Invalid or unresolved results do not remove a candidate.

Feature and component state symbols become meaningful only after Windows Installer has initialized costing and selection state. Callers analyzing earlier table phases should leave those symbols unresolved and avoid assuming final installation states.

#### Limits and gaps

Token count and nesting depth are bounded before evaluation. Invalid syntax returns a structured `Invalid` result with an offset and message. Empty conditions return `None`, matching the distinction made by `MsiEvaluateCondition`.

The evaluator models the documented expression language but does not reproduce custom-action side effects, property mutation order, AppSearch, costing, transforms, command-line overrides, or machine state automatically. Callers must project such evidence into the virtual context at the correct sequence phase.

#### Implementation mapping

- `Modules/Dumplings.Plugins/Plugins/Installer.MSI/Source/Managed/MSI/MsiConditionEvaluator.cs`: tokenizer, parser, abstract values, symbol namespaces, and three-valued evaluation.
- `Modules/Dumplings.Plugins/Plugins/Installer.MSI/Libraries/Installers/MSIAnalysis.psm1`: PowerShell context projection, structured result conversion, and architecture-condition use shared by both readers.

## Bounds and malformed input

Base partial reads and the managed inspection snapshot default to an 8 MiB logical read budget (configurable up to 32 MiB). MSI enrichment exports have separate caps: up to 128 MiB per binary stream, or 16 MiB for Chromium signature evidence. A transport such as HTTP Range needs its own request and transfer limits.

## Performance considerations

The native reader and managed snapshot feed the same classifier. The managed inspector obtains the snapshot first and reads selected embedded streams separately when the classifier needs them. The `msi` registry's `InspectPartial` is a narrower portable Property/optional SummaryInformation read regardless of the full reader setting. It skips the full probe.

## Known gaps

The managed inspector does not accept transform or patch sidecars. On Windows, the native DTF inspector can apply an MST and apply database transforms extracted from an MSP before reading metadata. It does not install the MSI, apply file deltas, or reproduce patch servicing and sequencing. Managed file extraction always uses its own portable backend, even when full inspection uses DTF.

## Implementation mapping

`Installer.MSI/Plugin.psd1` loads the native `MSI.psm1`, managed `MSIManaged.psm1`, bounded database and copy APIs in `MSIPartial.psm1`, and `MSIExtraction.psm1`. Its `Runtime.ps1` provides `installer.msi` and registers the `msi` pipeline contribution (`Reader` in `Defaults.psd1` selects `Native` or `Managed`, while `InspectPartial` and `Expand` route independently of `Reader`). This owner is under `Modules/Dumplings.Plugins/Plugins/Installer.MSI`.

## Representative fixtures

`MSIFamilyPartial.Tests.ps1` exercises both reader settings and a bounded HTTP member. `MSIManaged.Tests.ps1` compares selected cached fixtures with the native projection on Windows and checks that a borrowed stream is restored and left open. These assertions cover the selected inputs and do not generalize to all databases or builder releases.

## Source references

- [Microsoft: Conditional Statement Syntax](https://learn.microsoft.com/en-us/windows/win32/msi/conditional-statement-syntax)
- [Microsoft: Examples of Conditional Statement Syntax](https://learn.microsoft.com/en-us/windows/win32/msi/examples-of-conditional-statement-syntax)
- [Microsoft: MsiEvaluateCondition](https://learn.microsoft.com/en-us/windows/win32/api/msiquery/nf-msiquery-msievaluateconditionw)
- [Microsoft: Using Properties in Conditional Statements](https://learn.microsoft.com/en-us/windows/win32/msi/using-properties-in-conditional-statements)

- [WiX Toolset](https://github.com/wixtoolset/wix)
- [Microsoft: Word Count Summary property](https://learn.microsoft.com/en-us/windows/win32/msi/word-count-summary)
- [Microsoft: MsiRunningElevated property](https://learn.microsoft.com/en-us/windows/win32/msi/msirunningelevated-)
- [Microsoft: Using Windows Installer with UAC](https://learn.microsoft.com/en-us/windows/win32/msi/using-windows-installer-with-uac)
- [Chromium enterprise standalone MSI source](https://chromium.googlesource.com/chromium/src/+/main/chrome/updater/win/signing/enterprise_standalone_installer.wxs.xml)
- [Chromium Updater functional specification](https://chromium.googlesource.com/chromium/src/+/main/docs/updater/functional_spec.md)
- [Chromium Updater user manual](https://chromium.googlesource.com/chromium/src/+/main/docs/updater/user_manual.md)
- [Revenera: ISSetAllUsers custom action](https://docs.revenera.com/installshield27helplib/helplibrary/IHelpISSetAllUsers.htm)
