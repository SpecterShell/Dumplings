# install4j metadata model

See the [family overview](overview.md) for supported formats and source references.

## Metadata projection

### Configuration document

`i4jparams.conf` is the runtime description of the packaged application. Modern files have a `config` root with builder version/build attributes, application metadata, installer applications, launchers, variables, styles, and media settings. Historical files use related but smaller schemas.

The file holds static configuration with no transaction log. It records what the builder authored, while target-state conditions decide what executes.

### General application identity

Important application properties include:

| Property | Meaning |
| --- | --- |
| `applicationId` | Stable install4j application identity and usual uninstall-key name. |
| `applicationName` | Product name used by installer and launcher UI. |
| `applicationVersion` | Publisher-controlled application version. |
| `publisherName` / `publisherURL` | Publisher display and link values. |
| `defaultInstallationDirectory` | Runtime expression for the initial target directory. |
| `uninstallerFilename` / `uninstallerDirectory` | Installed maintenance launcher location. |
| `jreVersion` / `minJavaVersion` | Bundled or required Java evidence. |
| `bitness` | Media/application bitness selected by the builder. |

The application ID is not an MSI ProductCode. install4j IDs commonly use four groups of four decimal digits.

### Installer applications

A project can define installer, uninstaller, add/remove-program, response-file, or custom installer applications. Each application owns an ordered graph of screens and actions. Object class names identify standard runtime beans; object properties configure them.

GUI, console, and unattended paths can visit the same graph differently. Screens and form components may skip UI work in unattended mode while actions still execute.

### Standard actions relevant to installed state

| Action | Static significance |
| --- | --- |
| `RegisterAddRemoveAction` | Requests a Windows uninstall entry and supplies display values. |
| `RequestPrivilegesAction` | Describes when elevation is attempted and whether failure aborts. |
| `CreateFileAssociationAction` | Describes a Windows extension association. |
| File and directory actions | Contribute installed paths when their operands are literal. |
| Registry actions | Can add product state beyond the standard ARP action. |
| Run executable or script actions | Cross into child-process behavior. |

Action elevation, rollback, failure, and condition properties matter as much as the bean class. A class name alone does not prove that the action is reachable.

### Compiler variables

Compiler variables are resolved during media construction. Modern project and configuration files store their names and values separately. Literal references can therefore be expanded when all inputs are present.

Installer variables are runtime state. Common values include installation and response-file paths, media information, and values produced by earlier actions. Custom code can add or replace variables.

### Media and architecture

Media-set metadata controls architecture, platform, runtime bundling, output name, compression, and update behavior. One application ID can appear in multiple media files. The outer PE machine, configured bitness, bundled runtime, and installed native files are separate architecture evidence.

### Associations and protocols

File-association actions can expose extension, description, launcher, icon, and selection properties. Protocol registration can also be implemented through registry or custom code. Applications may defer either kind of registration to first run, outside install4j.

### Historical schemas

Generation 3 can omit explicit builder-version attributes and represents some associations as direct XML elements. Generation 4 is transitional. Later generations use Java-bean/XMLDecoder-style object properties for standard actions. Select schema routes as a whole and avoid mixing fields from different generations.

### Setup runtime

#### Native startup

The Windows launcher processes native command-line options, reads its overlay, decodes startup files, and locates a compatible Java runtime. Bundled-runtime media can unpack or use its private runtime. Runtime-independent media searches configured and system locations and can display an early native error before the Java installer starts.

The native stage also establishes the media path and logging context passed to the Java layer.

#### Installer application selection

After Java starts, the runtime reads `i4jparams.conf`, builds the installer application object graph, and chooses GUI, console, or unattended mode. The selected mode affects screen traversal and user interaction, but does not by itself suppress actions.

Common command-line behavior includes unattended mode, response-file input or creation, target-directory override, logging, and installer-variable values. Package-specific code can reject or reinterpret these options.

#### Screen and action traversal

Screens contain form components and ordered action lists. Action groups can nest other actions. The runtime evaluates conditions, mode restrictions, and failure policies before invoking each object.

```text
initialize installer context
  -> select installer application and mode
  -> visit screen or unattended handler
  -> evaluate action conditions
  -> execute elevated or normal action
  -> update variables and rollback stack
  -> continue, retry, skip, or abort
```

Standard actions have known contracts. Custom actions, scripts, listeners, and extension classes can perform arbitrary Java or native work.

#### Privilege transitions

`RequestPrivilegesAction` can request elevation for administrator and normal users, update the installation directory after the scope decision, and fail if elevation is unavailable or rejected. An elevated action can also use a helper process while the main UI remains unelevated.

This is why install4j media can be machine-only, privilege-dependent dual-scope, or user-fallback. Static properties describe possible paths; VM testing proves the result for a specific command line and account state.

#### Installation and rollback

The runtime installs files, registry entries, shortcuts, services, launchers, and associations through actions. Reversible actions register rollback work. An abort can leave effects created by custom code or external processes, because the runtime cannot automatically reverse arbitrary side effects.

#### Maintenance and updates

The installed uninstaller starts another configured installer application. Update launchers and update descriptors can download or select replacement media. Overwrite behavior, existing-installation detection, and maintenance choices can depend on actions and application code beyond the outer file format.

#### Exit behavior

Startup failures can come from the native launcher before Java starts. Runtime failures can come from validation, privilege acquisition, screens, actions, or custom code. Silent testing must record the process exit code and installed state; absence of visible UI is not enough to prove success.

### Uninstaller and ARP

#### Application identity

The install4j application ID is the normal Windows uninstall-key identity:

```text
Software\Microsoft\Windows\CurrentVersion\Uninstall\<ApplicationId>
```

It is a decimal grouped identifier such as `0804-2950-8354-4050` (and never an MSI GUID). Custom registry actions can create other identities, so the application ID is authoritative only when the registration route is present.

#### Registration action

`RegisterAddRemoveAction` creates the visible uninstall entry and writes display metadata derived from the application and action properties. Relevant values include display name, version, publisher, install location, icon, links, and the uninstall command.

Generation-3 media can use a built-in registration path associated with the generated uninstaller in place of the later explicit bean representation.

#### Registry scope

The registration action writes under HKLM when machine privileges are available and can fall back to HKCU for a user installation. `RequestPrivilegesAction` properties determine whether elevation is attempted, whether failure aborts, and whether the installation directory changes after the scope decision.

An installer that supports both outcomes does not necessarily provide a command line that lets WinGet choose the scope. Static scope capability and manifest-selectable scope are different questions.

#### Installed uninstaller

The generated uninstaller is placed under the configured uninstaller directory and filename. It starts the configured uninstaller application, which can run screens and actions just like installation media. The uninstall command normally references this launcher and the installation metadata maintained by install4j.

#### Upgrade and maintenance behavior

The application ID connects versions of the same product. Existing-installation checks, overwrite behavior, response values, and update actions decide whether a new setup updates in place, requests removal, or installs alongside an older copy.

`updates.xml` describes available media for install4j's update facilities. It is not the installed ARP database and does not replace the application ID.

#### Visibility and custom behavior

An authored installer can omit the registration action, condition it, or add custom registry writes. First-run code can also add associations or state after the installer exits. Static analysis should distinguish the standard ARP route, literal custom writes, conditional effects, and application-owned behavior.

### Scripting and expressions

install4j has several evaluation systems. They run at different phases and must not be treated as one string-substitution language.

#### Compiler variables

`${compiler:name}` references are expanded by the builder. They are suitable for build numbers, source roots, media names, and repeated project properties. When the value is recorded in the shipped configuration, static analysis can expand literal references.

#### Installer variables

Installer variables are mutable runtime values. The runtime provides built-in variables and actions can create more. Expressions can read them from paths, conditions, action properties, and custom code.

Values derived from account privileges, selected directories, previous installations, response files, or earlier actions cannot be resolved from the media alone unless the relevant scenario inputs are supplied.

#### Java expressions and scripts

Project properties can contain Java expressions or scripts compiled into custom code. They may call the install4j API, standard Java libraries, native bridges, or application classes. Their return value can control action conditions, display text, paths, or validation.

Serialized source text or a method reference is evidence that dynamic behavior exists. It is not equivalent to executing the expression.

#### Bean properties and object graphs

Standard screens, actions, and form components are Java beans. The builder serializes class identity and configured properties. Nested action lists form a control-flow graph even without custom source code.

A reader can interpret literal properties for selected standard classes. It must preserve unknown properties and custom classes as unresolved behavior.

#### Custom installer applications

Projects can define custom installer applications and extension points alongside or in place of the generated installer/uninstaller sequence. They still use the same launcher and configuration infrastructure but can replace large parts of the usual flow.

#### Response files

Response files provide runtime variable and response values. They are useful for automating screens whose unattended handlers consume named values. The ordinary `-q` route works only when all required interactions have unattended behavior or defaults.

#### Static-analysis boundary

Resolve compiler variables and literal standard-action properties. Keep runtime variables symbolic when their producer is unknown. Report custom classes, scripts, downloaded code, and native calls without guessing their effects.

### Identity domains

Several independent values can look like an install4j version or product ID:

| Identity | Meaning |
| --- | --- |
| Builder release | The install4j release used to compile the project, when `i4jparams.conf` records it. |
| Launcher generation | The serialized native-launcher and payload ABI selected by the catalog. |
| Launcher marker | Optional parameter-map value used by some vendor and builder media to identify a generation. |
| Application ID | Stable install4j product identity, normally written as the uninstall-key name. |
| Media set ID | Identity of one build target inside the project; it is not the ARP ProductCode. |
| PE product version | Version resource of the generated launcher or packaged application. It is not reliable builder-generation evidence. |
| Application version | Publisher-controlled version displayed by the installer and ARP entry. |

The Windows and Multi-Platform commercial editions use the same builder and media implementation. A license controls which targets can be built, so shipped Windows media cannot establish the purchased edition.
