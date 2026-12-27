# Scoped browser functions

## Scoped Playwright access

Use Playwright when HTTP and structured APIs cannot expose the source. Follow the [task source recipes](../../author-dumplings-task/references/sources/wrappers-and-providers.md) for browser-only sources. The commands below come from `Browser.Playwright` (`Activation = 'Lazy'`), which declares `Browser.WebDriver` for the shared lease broker and lifecycle helpers. In task scripts, call `Import-DumplingsPlugin 'Browser.Playwright'` before invoking these commands. Do not acquire a raw session in a task or retain a page, locator, context, browser, response, or JavaScript handle beyond the scoped call.

The owner's preset row accepts `config.LeaseDurationSeconds` (default 30) and `config.OperationTimeoutMilliseconds` (default 30,000). Standalone imports use the same `Defaults.psd1`. The lease duration sets a contention quantum and does not impose a hard duration limit on the script block. Core's positive `Timeout` bounds queue waiting; without it the queue wait is unbounded. The scope releases the lease in `finally`, resetting a successful session or recycling a failed one. Runner hooks also clean up task leases and close the pool on forced stop or shutdown.

### `Use-PlaywrightPage`

- **Owner:** `Plugins\Browser.Playwright\Libraries\Browser\Playwright.psm1`.
- **Schema:** `Use-PlaywrightPage [-ScriptBlock] <scriptblock> [-Browser <Chromium>] [-Channel <string>] [-Headless] [-BlockUrlPattern <string[]>] [-Stealth] [-DisableResources] [-BlockedDomain <string[]>] [-UserAgent <string>] [-Locale <string>] [-TimezoneId <string>] [-ExtraHTTPHeaders <IDictionary>] [-Proxy <uri>] [-ProxyCredential <pscredential>] [-ProxyBypass <string>] [-IgnoreHTTPSErrors] [-BlockWebRTC] [-DisableWebGL] [-DnsOverHttps] [-InitScriptPath <string>] [-ExtraBrowserArgument <string[]>] [-Screenshot]`.
- **Pipeline:** None.
- **Returns:** The script block's success-stream results, with ordinary PowerShell enumeration. The helper does not detach objects for you.
- **Use:** Run several dependent browser operations against one leased page.
- **Example:**

```powershell
Import-DumplingsPlugin 'Browser.Playwright'
$InstallerUrl = Use-PlaywrightPage -Headless -Stealth -ScriptBlock { param($Page) $null = Open-PlaywrightPage -Page $Page -Uri $DownloadPage; Read-PlaywrightLocator -Page $Page -Selector 'a.download' -Property Attribute -AttributeName href }
```

- **Notes:** The script block receives `Page`, `Context`, `Browser`, and `Session` in that order. Use the synchronous helpers below or `Wait-PlaywrightTask` inside the lease. Do not attach PowerShell scriptblocks to Playwright events or async callbacks. `-Screenshot` attempts a capture before release if a page exists, in `$DumplingsOutput` or local `Outputs`; its path is not part of the returned data.

If `-Channel` is omitted, Chromium uses `msedge`, or `chrome` with `-Stealth`. For a proxy, keep credentials out of the `-Proxy` URI and use `-ProxyCredential`.

### `Invoke-PlaywrightFetch`

- **Owner:** `Plugins\Browser.Playwright\Libraries\Browser\Playwright.psm1`.
- **Schema:** `Invoke-PlaywrightFetch [-Uri] <uri> [-Cookie <IDictionary[]>] [-PageSetup <scriptblock>] [-PageAction <scriptblock>] [-CaptureXhr <string>] [-GoogleSearch <bool>] [-WaitUntil <Commit|DOMContentLoaded|Load|NetworkIdle>] [-NetworkIdle] [-WaitSelector <string>] [-WaitSelectorState <Attached|Detached|Visible|Hidden>] [-WaitMilliseconds <int>] [-SolveCloudflare] [-MaximumRetryCount <int>] [-RetryIntervalSeconds <int>] [-Screenshot] [<Playwright session parameters>]`.
- **Pipeline:** None.
- **Returns:** A detached object: `Uri` is the final page URI, `Content` is rendered HTML, `Text` is the body text, and `CapturedResponses` contains matching response records. `StatusCode`, `StatusDescription`, `IsSuccessStatusCode`, and `Headers` describe the navigation response. The result also carries `BrowserVersion`, `CloudflareChallenge`, `CloudflareChallengeActive`, and `AttemptCount`.
- **Use:** Perform one bounded browser fetch without manually managing a page lease.
- **Example:**

```powershell
Import-DumplingsPlugin 'Browser.Playwright'
$Evidence = Invoke-PlaywrightFetch -Uri $DownloadPage -Headless -WaitSelector 'a.download' -GoogleSearch:$false
```

- **Notes:** Accepts HTTP(S) only. `PageSetup` runs once with page and context; `PageAction` runs within each applicable attempt with page, context, and navigation response. Their output is discarded. `CaptureXhr` takes a regex. `GoogleSearch` defaults to true and supplies a Google referer when no referer header is set; use `-GoogleSearch:$false` to omit that default. `-SolveCloudflare` requires `-Stealth` and is best effort.

### `Open-PlaywrightPage`

- **Owner:** `Plugins\Browser.Playwright\Libraries\Browser\Playwright.psm1`.
- **Schema:** `Open-PlaywrightPage [-Page] <object> [-Uri] <uri> [[-WaitUntil] <Commit|DOMContentLoaded|Load|NetworkIdle>] [[-Referer] <uri>]`.
- **Pipeline:** None.
- **Returns:** A live Playwright `IResponse` for use inside the lease. A `data:` or `about:` navigation can return null; HTTP(S) with no response throws.
- **Use:** Navigate the page supplied by `Use-PlaywrightPage`.
- **Example:**

```powershell
$null = Open-PlaywrightPage -Page $Page -Uri $DownloadPage -WaitUntil Load
```

- **Notes:** Do not return the response object from the lease.

### `Read-PlaywrightLocator`

- **Owner:** `Plugins\Browser.Playwright\Libraries\Browser\Playwright.psm1`.
- **Schema:** `Read-PlaywrightLocator [-Page] <object> [-Selector] <string> [[-Property] <InnerHTML|InnerText|TextContent|Attribute>] [[-AttributeName] <string>] [[-State] <Attached|Visible>] [[-TimeoutMilliseconds] <int>] [-Optional]`.
- **Pipeline:** None.
- **Returns:** One detached string or null for an optional missing locator.
- **Use:** Wait for one element and read its content or attribute without leaking a locator.
- **Example:**

```powershell
$Href = Read-PlaywrightLocator -Page $Page -Selector 'a.download' -Property Attribute -AttributeName href
```

- **Notes:** Reads the first match. `-AttributeName` is required for `-Property Attribute`. An absent attribute can return null even when the element exists. `-Optional` suppresses the locator wait failure while still surfacing errors during value reading. Prefix XPath selectors with `xpath=`.

### `Read-PlaywrightPageContent`

- **Owner:** `Plugins\Browser.Playwright\Libraries\Browser\Playwright.psm1`.
- **Schema:** `Read-PlaywrightPageContent [-Page] <object>`.
- **Pipeline:** None.
- **Returns:** The current page HTML as detached text.
- **Use:** Pass the rendered document to PowerHTML after the lease.
- **Example:**

```powershell
$Html = Read-PlaywrightPageContent -Page $Page
```

- **Notes:** Return the string from the scoped block. Keep the page within the lease.

### `Invoke-PlaywrightJavaScript`

- **Owner:** `Plugins\Browser.Playwright\Libraries\Browser\Playwright.psm1`.
- **Schema:** `Invoke-PlaywrightJavaScript [-Page] <object> [-Expression] <string> [[-Argument] <object>] [[-TimeoutMilliseconds] <int>]`.
- **Pipeline:** None.
- **Returns:** A JSON-safe PowerShell value detached from the browser.
- **Use:** Read application state that is exposed only through page JavaScript.
- **Example:**

```powershell
$Data = Invoke-PlaywrightJavaScript -Page $Page -Expression '() => window.__INITIAL_STATE__'
```

- **Notes:** The expression must be a JavaScript function. Arguments and results must be JSON serializable.
