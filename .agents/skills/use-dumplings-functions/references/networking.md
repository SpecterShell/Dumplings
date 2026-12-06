# Networking functions

## Networking and source retrieval

For source selection and package examples, use [task source guidance](../../author-dumplings-task/references/sources/selection.md) and [release providers](../../author-dumplings-task/references/sources/pages-and-releases.md). A provider such as `github-release` owns the task's retrieval contract. Use the commands here when the script needs to make its own request or process its result.

### `Invoke-GitHubApi`

- **Owner:** `Plugins\Network.GitHub\Network.GitHub.psm1`.
- **Schema:** `Invoke-GitHubApi -Uri <uri> [-Token <object>] [-AllowNonGitHubUri] [<Invoke-RestMethod parameters>]`. This is a checked-in native cmdlet proxy; `Get-Command Invoke-GitHubApi -Syntax` shows its parameter sets.
- **Pipeline:** Matches the applicable `Invoke-RestMethod` parameter set.
- **Returns:** Parsed REST or GraphQL data; top-level arrays are enumerated for callers. Forwarded options such as `-OutFile` can change whether data is emitted.
- **Use:** Call GitHub REST and GraphQL endpoints with automatic token handling and GitHub error formatting.
- **Example:**

```powershell
$Release = Invoke-GitHubApi -Uri 'https://api.github.com/repos/owner/repository/releases/latest'
```

- **Notes:** The proxy forces bearer authentication using `-Token` (plain text or `SecureString`) or `GH_DUMPLINGS_TOKEN`. No anonymous fallback. It supplies JSON defaults, serializes dictionary bodies, and raises terminating errors for GitHub REST failures and GraphQL `errors` even on HTTP 200. The credential guard accepts only HTTPS on port 443 at `api.github.com` or `uploads.github.com`, without userinfo. It also rejects `-PreserveAuthorizationOnRedirect` unless the caller explicitly overrides the guard with `-AllowNonGitHubUri`. Do not use that override for ordinary GitHub calls.

### `Join-Uri`

- **Owner:** `Plugins\Network.Web\Libraries\Networking\Web.psm1`.
- **Schema:** `Join-Uri [-Uri] <uri[]> [-ChildUri] <string[]> [[-AdditionalChildUri] <string[]>]`.
- **Pipeline:** Accepts the base URI by value.
- **Returns:** One absolute URI string per base URI, after applying all child components in order.
- **Use:** Resolve relative links without manual slash handling.
- **Example:**

```powershell
$InstallerUrl = Join-Uri $DownloadPage $Link.href
```

- **Notes:** Child values are applied in order. Verify the resulting host before recording an installer URL.

### `Split-Uri`

- **Owner:** `Plugins\Network.Web\Libraries\Networking\Web.psm1`.
- **Schema:** `Split-Uri [-Uri] <uri> [-Parent]`, `Split-Uri [-Uri] <uri> [-LeftPart <UriPartial>]`, or `Split-Uri [-Uri] <uri> [-Components <UriComponents[]>] [-Format <UriFormat>]`.
- **Pipeline:** Accepts the URI by value.
- **Returns:** The selected URI portion as a string.
- **Use:** Obtain a parent URL, origin, path, or another structured URI component.
- **Example:**

```powershell
$FeedRoot = Split-Uri $FeedUrl -Parent
```

- **Notes:** Prefer this helper over string replacement when the operation is based on URI structure.

### `Get-RedirectedUrl`

- **Owner:** `Plugins\Network.Web\Libraries\Networking\Web.psm1`.
- **Schema:** `Get-RedirectedUrl [<Invoke-WebRequest arguments except -Method>]`.
- **Pipeline:** None. Arguments are forwarded via `@args`, with `-Method Head` supplied by the wrapper.
- **Returns:** The final absolute request URI as a string.
- **Use:** Follow the complete redirect chain through a HEAD request.
- **Example:**

```powershell
$InstallerUrl = Get-RedirectedUrl -Uri $DownloadUrl -UserAgent $DumplingsBrowserUserAgent
```

- **Notes:** Do not pass `-Method` to this wrapper. For GET, use `Get-RedirectedUrls -Method GET` and take the last returned URI, or `Get-WebResponseHeader -Method GET` when you also need the successful response's headers.

### `Get-RedirectedUrl1st`

- **Owner:** `Plugins\Network.Web\Libraries\Networking\Web.psm1`.
- **Schema:** `Get-RedirectedUrl1st [<Get-RedirectedUrls arguments>]`.
- **Pipeline:** None. Arguments are forwarded via `@args`.
- **Returns:** The first redirect target, or the original URI when no redirect occurs.
- **Use:** Capture only the first hop from a stable publisher endpoint.
- **Example:**

```powershell
$FirstTarget = Get-RedirectedUrl1st -Uri $DownloadUrl -Method GET
```

- **Notes:** Stops after the first output; it does not resolve the rest of the chain.

### `Get-RedirectedUrls`

- **Owner:** `Plugins\Network.Web\Libraries\Networking\Web.psm1`.
- **Schema:** `Get-RedirectedUrls [-Uri] <string> [-Method <GET|HEAD>] [-Headers <IDictionary>] [-UserAgent <string>] [-ConnectionTimeoutSeconds <int>]`.
- **Pipeline:** Accepts the URI by value.
- **Returns:** Redirect targets in order, or the original URI when no redirect occurs.
- **Use:** Inspect each hop and detect version-bearing or suspicious domain changes.
- **Example:**

```powershell
$RedirectChain = @(Get-RedirectedUrls -Uri $DownloadUrl -Method GET -UserAgent $DumplingsBrowserUserAgent)
```

- **Notes:** Defaults to HEAD and follows absolute `Location` values with automatic redirects disabled. It sends the supplied headers on every hop and does not validate the final status. Do not send sensitive headers through an untrusted redirect chain. The helper disposes the client even if the downstream pipeline stops early. A zero or omitted timeout leaves the client timeout unbounded.

### `Get-WebResponseHeader`

- **Owner:** `Plugins\Network.Web\Libraries\Networking\Web.psm1`.
- **Schema:** `Get-WebResponseHeader [-Uri] <string> [-Method <GET|HEAD>] [-Headers <IDictionary>] [-UserAgent <string>] [-ConnectionTimeoutSeconds <int>]`.
- **Pipeline:** Accepts the URI by value.
- **Returns:** An object with `StatusCode`, `ReasonPhrase`, final `RequestUri` as a string, and a case-insensitive `Headers` dictionary of value arrays. A non-success HTTP status throws.
- **Use:** Read response headers without buffering the response body.
- **Example:**

```powershell
$Response = Get-WebResponseHeader -Uri $InstallerUrl -Method GET -UserAgent $DumplingsDefaultUserAgent
```

- **Notes:** Defaults to GET, follows redirects automatically, and disposes the request, response, and client without reading the body. For installer validators and native client behavior, use the [versionless source workflow](../../author-dumplings-task/references/sources/versionless.md).

### `Read-ResponseContent`

- **Owner:** `Plugins\Network.Web\Libraries\Networking\Web.psm1`.
- **Schema:** `Read-ResponseContent [-RawContentStream] <Stream> [-Encoding <string>]`.
- **Pipeline:** Accepts a stream directly or the `RawContentStream` property by name.
- **Returns:** Decoded response text.
- **Use:** Decode feeds that may contain a BOM or use a non-default encoding.
- **Example:**

```powershell
$FeedText = Invoke-WebRequest -Uri $FeedUrl | Read-ResponseContent
```

- **Notes:** Requires a seekable stream. It rewinds to zero, consumes it to EOF, and leaves it open. It defaults to UTF-8 with BOM detection. Supply `-Encoding` for a known source encoding. For a bounded read that preserves position, use [Read-BoundedTextStream](content-data.md#read-boundedtextstream).

### `Get-EmbeddedJson`

- **Owner:** `Plugins\Network.Web\Libraries\Networking\Web.psm1`.
- **Schema:** `Get-EmbeddedJson [-Content] <string> [-StartsFrom <string>]`.
- **Pipeline:** Accepts content by value or property name.
- **Returns:** Text from the first parsed value after the supplied marker. Use for JSON objects or arrays; the result is the parsed value's string form (scalar values are not guaranteed to be valid JSON reserializations).
- **Use:** Remove a JSONP callback or another fixed prefix before normal JSON conversion.
- **Example:**

```powershell
$Data = $ResponseText | Get-EmbeddedJson -StartsFrom 'callback(' | ConvertFrom-Json -AsHashtable
```

- **Notes:** `StartsFrom` locates a literal marker; it is not a regex or a search for the next valid JSON fragment. Verify the marker exists or pass an already-isolated JSON string. Trailing callback text is permitted, but invalid input at the selected start still fails.

### `Get-EmbeddedLinks`

`Get-EmbeddedLinks [-Content] <string>` is exported by `Network.Web`. It accepts nonempty HTML by value or through a `Content` property. It returns one non-enumerated `PSCustomObject[]` in input and document order, even with one or no matches.

```powershell
$Links = $Response.Content | Get-EmbeddedLinks
$InstallerUrl = $Links.Where({ $_.href.EndsWith('.exe') }, 'First')[0].href
```

The output array is not enumerated. Assign it before piping individual links to `Where-Object` or `ForEach-Object`, as in `$Links | Where-Object { $_.href.EndsWith('.exe') }`. A command directly after `Get-EmbeddedLinks` receives the whole array once.

## WinGet transport

`Network.Web` uses PowerShell or .NET HTTP (distinct from the WinGet transport). For a WinINet redirect or header probe, use `Get-WinGetWinINetRedirectedUrl` or `Get-WinGetWinINetResponseHeader` from `WinGet.Download`. Those commands accept `-Proxy <string>` and `-Header <IDictionary>`, singular. Do not forward those parameters to the `Network.Web` chain probe. See the [WinGet.Download owner](../../../../Modules/Dumplings.Plugins/Plugins/WinGet.Download/README.md) for transport and range contracts and [versionless source tracking](../../author-dumplings-task/references/sources/versionless.md) for task use.
