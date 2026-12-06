# install4j architecture

See the [family overview](overview.md) for supported formats and source references.

## Parsing behavior

### Authoring model

An install4j project is XML. Its major object groups are the application, launchers, installer GUI, media sets, files, runtime selection, compiler variables, and optional update configuration. A project can emit several media files with different platforms, architectures, runtime policies, and names.

```text
project
+-- application identity and Java requirements
+-- distribution tree and source files
+-- launchers and services
+-- installer and uninstaller applications
|   +-- screens and form components
|   `-- ordered actions and action groups
+-- compiler variables and custom code
`-- media sets
    +-- Windows x86/x64/ARM64 setup
    +-- bundled-runtime or runtime-independent media
    `-- archive, MSI, or other supported output
```

The authoring project is richer than the shipped setup configuration. Build logic resolves source-only paths, excludes unused objects, and converts bean properties into the runtime representation.

### Native launcher layer

The Windows setup begins as a native PE executable. It owns early command-line handling, working-directory setup, integrity checks, Java discovery, and the transition into the Java runtime. This layer must work before any installer screen or Java action can execute.

The PE architecture is the launcher architecture. A media set may carry a Java runtime and application files with their own architecture requirements. The installed launchers generated for the application are separate native programs.

### Java installer layer

`i4jruntime.jar` implements the installer framework. `i4jparams.conf` describes the selected installer application and its object graph. The runtime creates screen, form-component, and action objects, applies serialized properties, and walks the configured sequence for GUI, console, or unattended mode.

Custom code can enter through project classes, extension JARs, script expressions, event listeners, and custom installer applications. These calls are normal Java execution and are not constrained to declarative effects.

### Content layer

The launcher needs a small startup set immediately. Larger application files are catalogued separately and are commonly compressed as a ZIP carried by an LZMA stream.

```text
startup set
+-- runtime/configuration needed to enter Java
`-- small resources needed before content extraction

content set
+-- application files
+-- generated native launchers
+-- optional runtime image
+-- user and extension JARs
`-- installed uninstaller resources
```

Some media keeps application data external or downloads it later. The local configuration remains useful even when the complete installed tree is absent.

### Maintenance layer

The installed uninstaller is another install4j launcher. It reads installation metadata and runs the configured uninstaller application. Update and response files can alter the path through the same installer object graph.

ARP registration is an authored runtime action; the PE launcher does not perform it unconditionally. The application ID normally names the uninstall key, while the registration action controls displayed values and visibility.

### Format history

The useful format identity is the serialized Windows media generation. A PE version resource or packaged application version does not select record layouts.

#### Generation matrix

| Generation | Launcher route | Startup framing | Content route | Configuration route |
| --- | --- | --- | --- | --- |
| 3.x | Direct legacy maps | `int32 LE` length plus XOR-88 | inline `content.zip` | `Legacy3Xml` |
| 4.x | Direct legacy maps | `int64 LE` length plus XOR-88 | ContentCollector `.000` LZMA-to-ZIP | `Legacy4Xml` |
| 5.x | CRC-bounded modern overlay | `int64 LE` length plus XOR-88 | ContentCollector `0.dat` | `ModernXml` |
| 6.x-9.x | Modern overlay | same modern framing | LZMA-to-ZIP, optional Pack200 members | `ModernXml` |
| 10.x-13.x | Modern overlay | same modern framing | LZMA-to-ZIP, no Pack200 requirement | `ModernXml` |

#### Marker history

Observed generation markers include:

| Generation | Marker family |
| --- | --- |
| 3 | `L-INGO#<digits>-` |
| 4 | `L-EJ_TECHNOLOGIES#<digits>-` and compatible `M4` forms |
| 5-13 | `[LS]-M<major>-<vendor>#<digits>-` |

Vendor builder and package media use tokens such as `EJT`, `PORTSWIGGER_LTD`, `OWASP_ZAP`, and `QOPPA_SOFTWARE_LLC`. The token is not the application publisher field.

The marker is optional in modern application media. A controlled install4j 11.0.5 Windows x64 setup has a valid modern CRC-bounded launcher and complete `i4jparams.conf` but no parameter-2000 marker. In this route, the configuration's explicit builder version selects the generation after launcher validation.

#### Character and integer encodings

Legacy and modern parameter maps use UTF-8 and UTF-16LE values with little-endian framing. ContentCollector records retain Java `DataInput` big-endian integers and modified UTF-8 names across generations.

#### Runtime packing transitions

Install4j 3 stores an ordinary ZIP startup payload. Later generations use LZMA for the application archive. Pack200 can appear in generations 4 through 9. Generation 10 and later aligns with Java releases where Pack200 is no longer a required reconstruction path. Modern media can target ARM64 as well as x86 and x64.

#### Edition attribution

The commercial Windows and Multi-Platform editions share generated Windows media. The license controls builder capabilities and does not add a reliable edition field to the output. Edition attribution from setup bytes is therefore not available.

#### Future generations

A future marker can tentatively reuse the newest modern route only when the launcher CRC, counts, ranges, startup records, content table, and stream boundaries all validate. Markerless future media also needs an explicit builder generation in decoded configuration. A nearest-version guess without these checks is unsafe.

### Compiler and output

#### Project loading

The builder reads the `.install4j` project, imported projects, compiler variables, media definitions, source paths, and extension descriptors. It validates object references before collecting files. IDs in the project connect screens, actions, launchers, file sets, and media sets. They are not generally preserved as user-facing product identities.

#### Variable expansion

Compiler variables use `${compiler:name}` syntax. The builder resolves them in project properties and generated configuration. Installer variables use a different runtime namespace and survive into the media when their value depends on the target machine.

Build-time expansion also resolves source paths, application version values, generated media names, and platform-specific conditions. An unresolved runtime expression must not be treated as a literal installed path.

The Windows media architecture selects a different native launcher. Controlled install4j 11 output uses configuration `bitness="32"` for x86 and `bitness="64"` for both x64 and ARM64. The PE machine field therefore remains authoritative for distinguishing ARM64 from x64; configuration bitness alone cannot do so.

#### File collection

The distribution tree maps source files into installation components. During a build, install4j filters the tree for the selected media set, generates native launchers, collects custom code, and selects a Java runtime when bundling is enabled.

The compiler can download a JDK to compile launchers or create a reduced runtime image. That build JDK is separate from whether the resulting media contains a runtime. A runtime-independent setup can therefore require a JDK during its build while remaining small and requiring Java on the target system.

In generated Windows media, `general@jreVersion` in `i4jparams.conf` records the private runtime version and the startup-file catalog names its archive (`jre.tar.gz` in current media). Runtime-independent media leaves `jreVersion` empty but retains `general@minJavaVersion`. A paired install4j 11 build confirms that these fields distinguish runtime policy without relying on media filenames or file-size heuristics.

#### Installer graph serialization

Screens, actions, form components, styles, launchers, and their bean properties are serialized into `i4jparams.conf`. Standard objects are identified by their runtime classes. Custom classes and extension metadata are packaged in JARs.

The builder emits the application ID and application version into configuration data. Some generated media also writes a launcher-generation marker into parameter `2000`; controlled install4j 11 application media shows that this marker is optional even when the modern launcher record is complete.

#### Native media assembly

For Windows setup EXEs, the builder selects a native launcher stub, writes PE resources, serializes launcher parameter maps, appends transformed startup files, then writes the content catalog and payload streams.

```text
native stub
  -> PE resources and version information
  -> launcher overlay and startup records
  -> ContentCollector descriptors
  -> compressed application/runtime archive
  -> optional signature
```

Generation 3 uses an inline ZIP. Generation 4 uses a split `.000` LZMA stream. Modern generations normally use `0.dat`, which expands to a ZIP archive.

#### Build outputs

A build can emit setup executables, archives, checksums, and `updates.xml`. Media names and update URLs come from the media-set configuration and are independent of the application ID. The same project can emit several files with the same product identity but different architectures or runtime policies.

Signing occurs after the executable content is assembled. PE certificate data must therefore be excluded when locating the physical overlay boundary.

### One media file contains several programs

An install4j Windows setup is a native launcher that starts a Java installer application. The setup executable also carries configuration and application payloads needed before Java code can run.

```text
Windows setup.exe
+-- native PE launcher
|   +-- platform startup and Java discovery
|   +-- error messages and launcher resources
|   `-- overlay reader
`-- install4j overlay
    +-- launcher parameter maps
    +-- XOR-transformed startup files
    |   +-- i4jruntime.jar
    |   +-- i4jparams.conf
    |   `-- icons and installer resources
    +-- ContentCollector file catalog
    +-- compressed application archive
    `-- optional bundled Java runtime
```

The native launcher is enough to display startup failures and locate a Java runtime. Installer screens and actions are Java objects described by `i4jparams.conf` and implemented by `i4jruntime.jar`, user code, or extension JARs.

### Build-time and run-time models

```text
Build time
+-- parse .install4j project XML
+-- resolve compiler variables and source paths
+-- collect application files and runtime components
+-- serialize installer applications, screens, actions, and launchers
+-- generate native platform launchers
`-- compress and sign selected media files

Native startup
+-- parse launcher parameter maps and startup-file table
+-- locate or unpack a suitable Java runtime
+-- read i4jparams.conf and prepare the class path
`-- start the selected installer application

Installer runtime
+-- select GUI, console, or unattended mode
+-- evaluate screens, actions, conditions, and response values
+-- request privileges when configured
+-- install files and create system state
+-- register maintenance and uninstall information
`-- commit, roll back, or return an exit code

First application run
`-- outside install4j; the application may create additional state
```

Compiler variables are normally replaced before the media is written. Runtime installer variables and custom Java code can still change paths, conditions, registry values, and control flow on the target machine.

## Limits and gaps

### Trust boundaries

Static analysis crosses four trust boundaries:

- Native launcher records can be parsed and range-checked.
- Configuration XML can be decoded as data.
- Standard action classes can be interpreted only to the extent their serialized properties define behavior.
- Custom Java/native code and target-machine state remain opaque without a separate code analysis or VM observation.
