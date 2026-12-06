# Text and structured-data functions

## Text and structured data

These are conversion APIs. For note selection and cleanup recipes, use [HTML and Markdown release notes](../../author-dumplings-task/references/release/html-markdown.md) or [structured release metadata](../../author-dumplings-task/references/release/feeds-text.md). Parse source data and choose the relevant content before formatting human-readable text.

### `Format-Text`

- **Owner:** `Plugins\Content.Format\Libraries\Data\Format.psm1`.
- **Schema:** `Format-Text [-Text] <string>`.
- **Pipeline:** Accepts one or more strings and combines them.
- **Returns:** One normalized string.
- **Use:** Finalize release notes and descriptions for WinGet YAML.
- **Example:**

```powershell
$ReleaseNotes = $SelectedNotesText | Format-Text
```

- **Notes:** The helper normalizes line endings and whitespace, removes validator-blocked control characters, decodes entities, and applies the project's CJK spacing rules. Process source structure before calling it.

### `Get-TextContent`

- **Owner:** `Plugins\Content.Html\Libraries\Data\HTML.psm1`.
- **Schema:** `Get-TextContent [[-Node] <object>] [[-TableSpanMode] <Repeat|Empty|AdvancedTableXT>] [[-HeaderlessTableMode] <Empty|FirstRow>]`.
- **Pipeline:** Accepts HtmlAgilityPack nodes.
- **Returns:** Text for the supplied nodes, with block and list formatting and Markdown pipe tables for supported HTML tables.
- **Use:** Convert selected PowerHTML nodes into manifest-ready source text.
- **Example:**

```powershell
$NotesText = Get-TextContent -Node $SelectedNode -TableSpanMode Repeat
```

- **Notes:** The defaults are `Repeat` for span continuations and `Empty` for the header of a headerless table. `AdvancedTableXT` emits viewer-specific merge markers; it is not ordinary WinGet note text.

### `Convert-MarkdownToHtml`

- **Owner:** `Plugins\Content.Html\Libraries\Data\HTML.psm1`.
- **Schema:** `Convert-MarkdownToHtml [-Content] <string> [[-Extensions] <string[]>]`.
- **Pipeline:** Accepts Markdown text by value or property name.
- **Returns:** The HtmlAgilityPack document node from PowerHTML's `ConvertFrom-Html`.
- **Use:** Route Markdown release notes through the same node-selection and text pipeline as HTML.
- **Example:**

```powershell
$NotesDocument = Convert-MarkdownToHtml -Content $MarkdownText -Extensions advanced
```

- **Notes:** Requires PowerHTML. `advanced` is the default extension set. Add `hardlinebreak` only when the source treats a single newline as a rendered break.

### `ConvertTo-HtmlDecodedText`

- **Owner:** `Plugins\Content.Html\Libraries\Data\HTML.psm1`.
- **Schema:** `ConvertTo-HtmlDecodedText [-Content] <string>`.
- **Pipeline:** Accepts content by value or property name.
- **Returns:** Text with HTML character entities decoded.
- **Use:** Decode a scalar that does not require DOM parsing.
- **Example:**

```powershell
$Title = $ApiResult.title | ConvertTo-HtmlDecodedText
```

- **Notes:** Use `ConvertFrom-Html` plus `Get-TextContent` when markup structure matters.

### `Split-LineEndings`

- **Owner:** `Plugins\Content.Text\Libraries\Data\Text.psm1`.
- **Schema:** `Split-LineEndings [-Content] <string>`.
- **Pipeline:** Accepts content by value or property name.
- **Returns:** Strings split on CRLF or LF, including empty lines.
- **Use:** Parse line-oriented feeds and changelogs without assuming the host line ending.
- **Example:**

```powershell
$Lines = $Content | Split-LineEndings
```

- **Notes:** Empty entries are preserved. Filter them only when the source format allows it.

### `ConvertTo-UnescapedUri`

- **Owner:** `Plugins\Content.Text\Libraries\Data\Text.psm1`.
- **Schema:** `ConvertTo-UnescapedUri [-Uri] <string>`.
- **Pipeline:** Accepts URI text by value.
- **Returns:** Percent-decoded URI text.
- **Use:** Decode a version or filename stored in an escaped URL.
- **Example:**

```powershell
$DecodedUrl = $InstallerUrl | ConvertTo-UnescapedUri
```

- **Notes:** Keep the original escaped URL for network requests. Decode only the portion used as metadata.

### `ConvertTo-Https`

- **Owner:** `Plugins\Content.Text\Libraries\Data\Text.psm1`.
- **Schema:** `ConvertTo-Https [-Uri] <string>`.
- **Pipeline:** Accepts URI text by value.
- **Returns:** The input with a lowercase `http://` prefix replaced by `https://`.
- **Use:** Apply a publisher-proven HTTP-to-HTTPS upgrade.
- **Example:**

```powershell
$InstallerUrl = $Link.href | ConvertTo-Https
```

- **Notes:** This performs a textual scheme replacement without testing connectivity. Probe the resulting URL before recording it.

### `ConvertFrom-Base64`

- **Owner:** `Plugins\Content.Text\Libraries\Data\Text.psm1`.
- **Schema:** `ConvertFrom-Base64 [-Content] <string> [-Encoding <string>]` or `ConvertFrom-Base64 [-Content] <string> [-AsByteStream]`.
- **Pipeline:** Accepts content by value or property name.
- **Returns:** Decoded text by default, or decoded bytes emitted to the pipeline with `-AsByteStream`. The latter does not return a .NET stream; use a typed array to collect the bytes.
- **Use:** Decode source-provided Base64 fields.
- **Example:**

```powershell
$DecodedText = $Payload | ConvertFrom-Base64 -Encoding UTF-8
[byte[]]$DecodedBytes = $Payload | ConvertFrom-Base64 -AsByteStream
```

- **Notes:** Both modes strip whitespace and add padding when possible to otherwise unpadded input. Invalid encoded lengths and non-Base64 characters fail. A decoded checksum is not automatically the manifest SHA256.

### `Read-BoundedTextStream`

- **Owner:** `Plugins/Content.Text/Libraries/Data/Text.psm1`.
- **Schema:** `Read-BoundedTextStream -Stream <Stream> -MaximumBytes <long> [-FallbackEncoding <string>] [-DetectBomlessUnicode] [-AllowUnicodeFallback]`.
- **Returns:** One decoded string, including an empty string for empty input.
- **Notes:** Reads from the current position to EOF within the byte limit and restores that position even on failure. The caller owns the readable, seekable stream. BOM detection is automatic. Opt into BOM-less UTF-16 detection or legacy fallback only when justified by the format. `Read-BoundedTextFile -Path <string> [-MaximumBytes <long>] [-FallbackEncoding <string>]` owns its file stream and defaults to a 16 MiB limit.

### `ConvertFrom-Xml`

- **Owner:** `Plugins\Data.Object\Libraries\Data\Object.psm1`.
- **Schema:** `ConvertFrom-Xml [-Content] <string>`.
- **Pipeline:** Accepts one or more XML strings and combines them.
- **Returns:** A `System.Xml.XmlDocument`.
- **Use:** Parse appcasts, property lists, and vendor XML after retrieving the source text.
- **Example:**

```powershell
$Document = ConvertFrom-Xml -Content $XmlText
```

- **Notes:** Combines input strings before parsing and normalizes line endings. For untrusted XML requiring explicit limits and DTD rejection, use `Read-BoundedXmlDocument`.

### `Read-BoundedXmlDocument`

- **Owner:** `Plugins/Data.Object/Libraries/Data/Object.psm1`.
- **Schema:** `Read-BoundedXmlDocument -Content <string> -MaximumCharacters <long>`.
- **Returns:** One `System.Xml.XmlDocument`. Parsing prohibits DTDs and disables external resolution.
- **Notes:** Pass raw decoded XML, without running it through `Format-Text`. The character limit applies to the XML document, including markup; bound the original byte read separately.

### `ConvertFrom-Ini`

- **Owner:** `Plugins\Data.Object\Libraries\Data\Object.psm1`.
- **Schema:** `ConvertFrom-Ini [-Content] <string> [-DuplicateKeyAction <Array|First|Last|Error>] [-CommentChars <char[]>] [-IgnoreComments]` or `ConvertFrom-Ini [-Path] <string> [-MaximumBytes <long>] [-FallbackEncoding <string>] [-DuplicateKeyAction <Array|First|Last|Error>] [-CommentChars <char[]>] [-IgnoreComments]`.
- **Pipeline:** The content parameter set accepts text by value or property name.
- **Returns:** A case-insensitive ordered dictionary of sections and keys.
- **Use:** Parse bounded installer or publisher INI metadata.
- **Example:**

```powershell
$Configuration = ConvertFrom-Ini -Path $IniPath -MaximumBytes 4MB -DuplicateKeyAction Last
```

- **Notes:** `Array` is the compatibility default for duplicate keys. The path parameter set detects BOMs and BOM-less UTF-16 and supports an explicit legacy fallback encoding.

### `ConvertTo-OrderedList`

- **Owner:** `Plugins\Content.Text\Libraries\Data\Text.psm1`.
- **Schema:** `ConvertTo-OrderedList [-Content] <string[]>`.
- **Pipeline:** Accepts strings by value or property name.
- **Returns:** One newline-joined numbered list.
- **Use:** Format line-oriented source entries as release-note list items.
- **Example:**

```powershell
$ReleaseNotes = $Items | ConvertTo-OrderedList | Format-Text
```

- **Notes:** Existing line breaks inside an input are also numbered. For multiple values, pipe individual strings as in the example; do not pass an array as one argument.

### `ConvertTo-UnorderedList`

- **Owner:** `Plugins\Content.Text\Libraries\Data\Text.psm1`.
- **Schema:** `ConvertTo-UnorderedList [-Content] <string[]>`.
- **Pipeline:** Accepts strings by value.
- **Returns:** One newline-joined list prefixed with `- `.
- **Use:** Format source entries that do not have an inherent order.
- **Example:**

```powershell
$ReleaseNotes = $Items | ConvertTo-UnorderedList | Format-Text
```

- **Notes:** Existing line breaks inside an input receive their own prefix. For multiple values, pipe individual strings as in the example; do not pass an array as one argument.

## Time conversion

### `ConvertFrom-UnixTimeSeconds`

- **Owner:** `Plugins\Data.Conversion\Data.Conversion.psm1`.
- **Schema:** `ConvertFrom-UnixTimeSeconds [-Seconds] <long>`.
- **Pipeline:** Accepts the timestamp by value.
- **Returns:** A UTC `DateTime`.
- **Use:** Convert Unix timestamps expressed in seconds.
- **Example:**

```powershell
$ReleaseTime = $Release.timestamp | ConvertFrom-UnixTimeSeconds
```

- **Notes:** Confirm the source unit before choosing this function.

### `ConvertFrom-UnixTimeMilliseconds`

- **Owner:** `Plugins\Data.Conversion\Data.Conversion.psm1`.
- **Schema:** `ConvertFrom-UnixTimeMilliseconds [-Milliseconds] <long>`.
- **Pipeline:** Accepts the timestamp by value.
- **Returns:** A UTC `DateTime`.
- **Use:** Convert Unix timestamps expressed in milliseconds.
- **Example:**

```powershell
$ReleaseTime = $Release.timestamp | ConvertFrom-UnixTimeMilliseconds
```

- **Notes:** A seconds value passed here produces an incorrect historical date. Verify the source schema.

### `ConvertTo-UtcDateTime`

- **Owner:** `Plugins\Data.Conversion\Data.Conversion.psm1`.
- **Schema:** `ConvertTo-UtcDateTime [-DateTime] <datetime> -Id <string>`.
- **Pipeline:** Accepts the local date by value.
- **Returns:** The equivalent UTC `DateTime`.
- **Use:** Convert a publisher date whose timezone is known but absent from the text.
- **Example:**

```powershell
$ReleaseTime = $PublishedAt | ConvertTo-UtcDateTime -Id 'China Standard Time'
```

- **Notes:** `-Id` is a system `TimeZoneInfo` identifier. Do not guess a timezone from language or publisher country.
