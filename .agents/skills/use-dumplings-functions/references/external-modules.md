# HTML and YAML module functions

## External modules loaded by Core

`Preference.yaml` lists [PowerHTML](https://github.com/JustinGrote/PowerHTML) and [powershell-yaml](https://github.com/cloudbase/powershell-yaml) as external modules. `PowerShellModules.psd1` pins PowerHTML 0.2.0 and powershell-yaml 0.4.12 in this checkout. They are not Dumplings plugin IDs. See [Load Dumplings plugins](plugin-loading.md) for standalone setup; do not add `Import-Module` for external modules in task scripts (use `Import-DumplingsPlugin '<PluginId>'` only for Lazy Dumplings plugins).

### `ConvertFrom-Html`

- **Owner:** PowerHTML.
- **Schema:** `ConvertFrom-Html [-Content] <string[]> [-Raw]`, `ConvertFrom-Html [-URI] <uri[]> [-Raw]`, or `ConvertFrom-Html [-Path] <FileInfo[]> [-Raw]`.
- **Pipeline:** Accepts strings, URIs, or `FileInfo` objects, including compatible input properties.
- **Returns:** The document node by default, or an `HtmlAgilityPack.HtmlDocument` with `-Raw`.
- **Use:** Parse HTML for XPath or node traversal.
- **Example:**

```powershell
$Document = ConvertFrom-Html -Content $Html
```

- **Notes:** `-URI` fetches through PowerHTML. Use `-Content` when the caller owns retrieval and decoding. See [PowerHTML extraction patterns](../../author-dumplings-task/references/release/html-markdown.md#powerhtml-extraction-patterns) for release-note selection.

### `ConvertFrom-Yaml`

- **Owner:** powershell-yaml.
- **Schema:** `ConvertFrom-Yaml [[-Yaml] <string>] [-AllDocuments] [-Ordered] [-UseMergingParser]`.
- **Pipeline:** Accepts YAML text by value.
- **Returns:** The first YAML document as PowerShell values by default. `-Ordered` changes the mapping type while keeping the shape of every document intact. With multiple documents, `-AllDocuments` emits their parsed values; collect the pipeline if result count matters.
- **Use:** Parse vendor YAML feeds and structured task data.
- **Example:**

```powershell
$Feed = $FeedText | ConvertFrom-Yaml -Ordered
```

- **Notes:** Use `-UseMergingParser` only when the source relies on YAML merge keys. Validate WinGet schemas separately after parsing.

### `ConvertTo-Yaml`

- **Owner:** powershell-yaml.
- **Schema:** `ConvertTo-Yaml [[-Data] <object>] [-OutFile <string>] [-JsonCompatible] [-UseFlowStyle] [-KeepArray] [-Force]` or `ConvertTo-Yaml [[-Data] <object>] [-OutFile <string>] [-Options <SerializationOptions>] [-UseFlowStyle] [-KeepArray] [-Force]`.
- **Pipeline:** Accepts data by value.
- **Returns:** YAML text when no output file is specified. `-OutFile` writes to an existing parent directory and does not return YAML text or a file object on success.
- **Use:** Serialize provider catalogs or task-owned structured output.
- **Example:**

```powershell
ConvertTo-Yaml -Data $Catalog -OutFile $CatalogPath -Options DisableAliases -Force
```

- **Notes:** Use ordered mappings for predictable key order and pass a collection with `-Data` when its shape matters. `-KeepArray` prevents the serializer from unwrapping a single pipeline item. `-Force` only permits replacing the target file. For WinGet, follow [manifest formatting and validation](../../author-winget-manifest/references/manifest/formatting-and-validation.md); YAML serialization does not validate the schema.
