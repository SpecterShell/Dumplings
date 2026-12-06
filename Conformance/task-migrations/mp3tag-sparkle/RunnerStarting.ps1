# SPDX-License-Identifier: MIT

param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

$fixture = Get-Content -LiteralPath (Join-Path $Context.RootPath 'fixture.json') -Raw | ConvertFrom-Json
if (!$fixture.provider) { return & (Join-Path $PSScriptRoot 'OriginalRunnerStarting.ps1') -Context $Context }

Add-Type -TypeDefinition @'
using System;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

public sealed class Mp3tagReplayHandler : HttpMessageHandler {
  private readonly string feed;
  private int requests;
  public int Requests => requests;

  public Mp3tagReplayHandler(string feed) { this.feed = feed; }

  protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token) {
    if (request.Method != HttpMethod.Get || request.RequestUri.AbsoluteUri != "https://download.mp3tag.de/versions.xml"
        || Interlocked.Increment(ref requests) != 1) {
      throw new InvalidOperationException("Unexpected appcast request: " + request.Method + " " + request.RequestUri);
    }
    return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) {
      Content = new StringContent(feed, Encoding.UTF8, "application/rss+xml")
    });
  }
}
'@
$handler = [Mp3tagReplayHandler]::new($fixture.feed)
$Context.Storage['Mp3tagReplayHandler'] = $handler
& (Join-Path $PSScriptRoot 'OriginalRunnerStarting.ps1') -Context $Context -HttpClient ([Net.Http.HttpClient]::new($handler))
