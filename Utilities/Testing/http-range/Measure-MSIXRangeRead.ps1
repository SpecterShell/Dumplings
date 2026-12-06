#Requires -Version 7.4
<#
.SYNOPSIS
  Trace pages needed for top-level MSIX metadata and optionally replay those reads over HTTPS.
.DESCRIPTION
  An experiment for a trusted fixture with a .fixture.json sidecar. It never executes an installer,
  updates a manifest, or treats a supplied whole-file digest as proof of partial remote bytes.
.PARAMETER Path
  Existing installer from the fixture depot. Its full local hash must match its sidecar.
.PARAMETER Replay
  Request the traced bytes from the sidecar URI. The client sends no credentials.
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$Path,
  [switch]$Replay
)

$ErrorActionPreference = 'Stop'
if (-not ('Dumplings.Experiments.ReadTrace' -as [type])) { Add-Type -Path "$PSScriptRoot/ReadTrace.cs" }
$file = Get-Item -LiteralPath $Path
$pin = Get-Content -LiteralPath ($file.FullName + '.fixture.json') -Raw | ConvertFrom-Json
if ($file.Length -ne $pin.Length -or (Get-FileHash -LiteralPath $file.FullName).Hash -ne $pin.Sha256) { throw 'Local fixture does not match its pin.' }
$stream = $file.OpenRead()
try {
  $trace = [Dumplings.Experiments.ReadTrace]::new($stream)
  $zip = [IO.Compression.ZipArchive]::new($trace, 'Read', $true)
  try {
    $manifest = $zip.GetEntry('AppxManifest.xml') ?? $zip.GetEntry('AppxMetadata/AppxBundleManifest.xml')
    $signature = $zip.GetEntry('AppxSignature.p7x')
    if (!$manifest) { throw 'Expected a package or bundle manifest.' }
    $entryHashes = [ordered]@{}
    foreach ($entry in $manifest, $signature) {
      if (!$entry) { continue }
      if ($entry.Length -gt 4MB) { throw 'Metadata entry exceeds the experiment limit.' }
      $entryStream = $entry.Open()
      try { $entryHashes[$entry.FullName] = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($entryStream)) }
      finally { $entryStream.Dispose() }
    }
  } finally { $zip.Dispose(); $trace.Dispose() }

  # Coalesce adjacent pages, up to 1 MiB per response. This is a best-case request count:
  # a live seekable reader only learns the next offset as the ZIP parser progresses.
  $ranges = [Collections.Generic.List[long[]]]::new()
  $bytes = 0L
  foreach ($page in $trace.Pages) {
    $start = $page * [Dumplings.Experiments.ReadTrace]::PageSize
    $end = [Math]::Min($start + [Dumplings.Experiments.ReadTrace]::PageSize, $file.Length) - 1
    if ($ranges.Count -and $ranges[-1][1] + 1 -eq $start -and $end - $ranges[-1][0] -lt 1MB) { $ranges[-1][1] = $end }
    else { $ranges.Add(@($start, $end)) }
    $bytes += $end - $start + 1
  }
  $result = [ordered]@{ Asset = $file.Name; FixtureBytes = $file.Length; MetadataEntryHashes = $entryHashes; Ranges = $ranges.Count; PlannedBodyBytes = $bytes; Replay = 'NotRequested'; MatchedBytes = 0L; ElapsedMs = $null }
  if ($Replay) {
    [uri]$uri = $pin.Uri
    if ($uri.Scheme -ne 'https' -or $uri.UserInfo) { throw 'Expected a public HTTPS fixture URL.' }
    $handler = [Net.Http.SocketsHttpHandler]::new()
    $handler.MaxResponseDrainSize = 0
    $handler.UseCookies = $false
    $client = [Net.Http.HttpClient]::new($handler)
    $etag = $null
    $clock = [Diagnostics.Stopwatch]::StartNew()
    try {
      if ($ranges.Count -gt 32 -or $bytes -gt 8MB) { throw 'Trace exceeds replay budget.' }
      foreach ($range in $ranges) {
        $count = [int]($range[1] - $range[0] + 1)
        $request = [Net.Http.HttpRequestMessage]::new('GET', $uri)
        $deadline = [Threading.CancellationTokenSource]::new([TimeSpan]::FromSeconds(30))
        $response = $null
        try {
          $request.Headers.Range = [Net.Http.Headers.RangeHeaderValue]::new($range[0], $range[1])
          $request.Headers.AcceptEncoding.ParseAdd('identity')
          if ($etag) { $request.Headers.IfMatch.Add($etag) }
          $response = $client.Send($request, [Net.Http.HttpCompletionOption]::ResponseHeadersRead, $deadline.Token)
          $cr = $response.Content.Headers.ContentRange
          $length = $response.Content.Headers.ContentLength
          if ([int]$response.StatusCode -ne 206) { throw "Range request returned HTTP $([int]$response.StatusCode)." }
          if (!$cr -or $cr.Unit -ne 'bytes' -or $cr.From -ne $range[0] -or $cr.To -ne $range[1] -or $cr.Length -ne $file.Length -or ($null -ne $length -and $length -ne $count) -or $response.Content.Headers.ContentEncoding.Where({ $_ -ne 'identity' }).Count) { throw 'Unexpected range, length, or encoding.' }
          $tag = $response.Headers.ETag
          if (!$tag -or $tag.IsWeak -or ($etag -and (!$etag.Equals($tag) -or $uri.AbsoluteUri -cne $response.RequestMessage.RequestUri.AbsoluteUri))) { throw 'No stable representation validator.' }
          $etag = $tag
          $uri = $response.RequestMessage.RequestUri
          $body = $response.Content.ReadAsStream()
          $actual = [byte[]]::new($count)
          $null = $body.ReadExactlyAsync([Memory[byte]]::new($actual), $deadline.Token).AsTask().GetAwaiter().GetResult()
          if ($null -eq $length -and $body.ReadAsync([byte[]]::new(1), 0, 1, $deadline.Token).GetAwaiter().GetResult() -ne 0) { throw 'Range body exceeded requested length.' }
          $expected = [byte[]]::new($count)
          $stream.Position = $range[0]
          $stream.ReadExactly($expected)
          if (![Linq.Enumerable]::SequenceEqual[byte]($actual, $expected)) { throw 'Remote bytes differ from the pinned local fixture.' }
          $result.MatchedBytes += $count
        } finally { ${response}?.Dispose(); $deadline.Dispose(); $request.Dispose() }
      }
      $result.Replay = 'MatchedPinnedRanges'
    } finally { $clock.Stop(); $result.ElapsedMs = $clock.ElapsedMilliseconds; $client.Dispose() }
  }
  [pscustomobject]$result
} finally { $stream.Dispose() }
