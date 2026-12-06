# dotNetInstaller metadata model

See the [family overview](overview.md) for supported formats and source references.

## Binary structure

### Configuration records

An install configuration can filter on LCID and OS ranges, require administrator rights, enable install or uninstall, configure logging, control reboot behavior, select UI strings, and contain component and completion routes. A reference configuration names another XML document and can include download evidence for that document.

The parser stores each document with its path, depth, and primary or reference status. It assigns stable configuration indices across the resolved graph. Missing, ambiguous, cyclic, over-depth, and schema-conflicting references remain diagnostics and unresolved evidence.

## Metadata projection

### Root document

The root element is `configurations`. It contains optional schema and file-attribute records plus install and reference configurations. Current documents keep mixed child records in authored order. Historical documents may group components, embedded files, and downloads under plural container elements.

```text
configurations
+-- schema
+-- fileattributes
+-- configuration type="install"
|   +-- component
|   +-- embedfile or embedfolder
|   +-- downloaddialog and download records
|   +-- installed checks and controls
|   `-- complete_command[_basic|_silent]
`-- configuration type="reference"
    +-- configfile filename="..."
    `-- download metadata
```

### Components

Supported component types are `msi`, `msp`, `msu`, `exe`, `cmd`, and `openfile`. Common fields include ID, display name, required or selected state, architecture and locale filters, installed checks, embedded files, download records, reboot policy, and error policy.

| Current attribute | Historical fallback |
| --- | --- |
| `display_name` | `description` |
| `required_install` | `required` |
| `selected_install` | `selected` |
| `lcid_filter` | `lcid` |
| `os_filter_min` and `os_filter_max` | `os_filter_greater` and `os_filter_smaller` retained separately |

Missing component IDs fall back to the resolved display name. Cabinet keys use the normalized final ID.

### Command model

The parser returns full, basic, and silent command candidates, the selected source attribute for each mode, whether fallback occurred, the resolved payload reference, candidate matches, working directory, and unattended proof.

MSI, MSP, and MSU records are projected into their `msiexec.exe` or `wusa.exe` forms. EXE records retain executable, parameters, response-file and install-directory fields. CMD and open-file records remain explicit arbitrary command evidence.

### Path resolution

`#CABPATH` resolves only against the owning component's cabinet namespace plus global files. Other path variables resolve only against explicit companion files. Matching order is exact logical path, resolved host-path suffix, then unique basename. Duplicate basenames remain ambiguous.

### Conditions and controls

Configuration and component architecture and LCID filters are deterministic. File, directory, registry, WMI, OS, and installed-product state are target-machine inputs. Product checks receive a focused projection, but they do not become the package ProductCode. UI controls are returned as typed attribute trees without executing them.

### Setup runtime

#### Startup and configuration routing

The launcher parses its command line, establishes UI level and logging, loads the embedded or `/ConfigFile` document, resolves reference configurations, filters configurations for locale and OS, then runs each applicable install configuration. The parser models this order without using the analysis host as the target machine.

#### UI mode fallback

Every command family uses the same source-backed selection order:

```text
full request:   full
basic request:  basic -> silent -> full
silent request: silent -> basic -> full
```

A fallback to `full` does not prove unattended behavior. The parser marks each route with `UsesModeFallback` and `IsUnattendedRouteProven`. `NestedInstallModes` contains only modes proven across every default-selected component. `InstallModes` describes outer runtime capabilities and must not be used alone for WinGet authoring.

#### Command-line capabilities

The parser searches exact null-terminated tokens in non-resource PE sections.

| Profile | Proven outer behavior |
| --- | --- |
| `LegacyQuiet` | `/q` |
| `BasicUI` | `/q`, `/qb` |
| `SplashControl` | `/q`, `/qb`, `/nosplash` |
| `RebootControl` | `/q`, `/qb`, `/nosplash`, `/noreboot` |
| `Unknown` | no safe unattended suggestion |

Logging is suggested only when both `log` and `logfile` tokens exist. `/ComponentArgs` is returned as a capability but is not authored automatically because one blanket value can corrupt mixed component types.

#### Downloads and references

Download records identify intended URLs, local names, hash or size evidence, and UI behavior. They do not make remote bytes available to static parsing. Callers can supply already acquired reference XML and companion payloads. The parser never performs network retrieval.

#### Completion commands

After component execution, a configuration can run `complete_command`, `complete_command_basic`, or `complete_command_silent`. The same mode fallback applies. These commands can launch the application or perform arbitrary side effects after a silent install. A completion command selected for silent mode produces a risk diagnostic even when component routes are unattended.

#### Scope and elevation

`administrator_required="true"` and a `requireAdministrator` PE manifest are elevation evidence. A selected nested MSI can provide scope evidence. Disagreement among configurations or target-state-dependent routes remains conditional. The parser does not convert a prerequisite installed check into package scope.

#### Reboot and exit behavior

Configuration and component fields control reboot requirements, mandatory reboot, auto-continue, run-on-reboot commands, error continuation, and reload behavior. `/noreboot` suppresses the requested reboot only on runtimes that expose the token. Child exit-code handling and arbitrary completion commands can alter the final outcome, so nonstandard success codes require artifact-specific or VM evidence.

### Uninstaller and ARP

#### Ownership rule

dotNetInstaller normally orchestrates other installers and does not create the final visible Apps & Features entry itself. The selected nested component is the owner. ProductCode, UpgradeCode, display metadata, scope, and visibility must therefore come from that component or installed-state evidence.

#### Nested MSI projection

The parser resolves configured MSI commands to embedded cabinet files or explicit companions and parses each distinct physical MSI once. It returns ProductCode, UpgradeCode, display metadata, scope, install-location property, MSI versus WiX evidence, ARP visibility, architecture, registry associations, and every configuration/component occurrence that selects the MSI.

If one distinct visible MSI exists, its identity can be projected to the wrapper. A hidden MSI keeps its ProductCode as nested evidence but does not create a visible `AppsAndFeaturesEntries` row. Multiple distinct MSIs require selection for the target installer entry.

#### Selection grammar

`Get-DotNetInstallerNestedMsiSelection` applies configuration and component architecture filters together with LCID filters. Positive lists are OR sets. Fully negated lists exclude matching values. Mixed positive and negated tokens are invalid, matching the runtime. No match and several matches remain explicit outcomes. The function never returns the first MSI merely because it appears first.

#### Non-MSI components

Nested EXE, CMD, open-file, MSP, and MSU components can install products or write registry state, but dotNetInstaller configuration does not prove their final ARP identity. Use the corresponding nested parser where bytes are available. Use VM installed-state comparison when custom commands, downloads, or target-state conditions own registration.

#### Wrapper uninstall behavior

Install configurations can enable uninstall and provide mode-specific uninstall commands for each component. The runtime uses the same full/basic/silent fallback as installation. This orchestration does not create a stable wrapper ProductCode. Uninstall support, optional-component prompts, and installed checks can change which child routes execute.

#### Manifest guidance

Author the selected nested ProductCode at installer level only when its route matches the manifest architecture and locale. Include Apps & Features overrides only for values that differ from the default locale or effective installer type. Do not combine ProductCodes from mutually exclusive configurations into one installer entry.
