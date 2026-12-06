# SPDX-License-Identifier: MIT

param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

$fixture = Get-Content -LiteralPath (Join-Path $Context.RootPath 'fixture.json') -Raw | ConvertFrom-Json
Add-Type -TypeDefinition @'
using System;
using System.Net;
using System.Net.Http;
using System.Threading;
using System.Threading.Tasks;

public sealed class AdobeFeedReplayHandler : HttpMessageHandler {
  private readonly Uri uri;
  private readonly string feed;
  private int requests;

  public AdobeFeedReplayHandler(string uri, string feed) {
    this.uri = new Uri(uri);
    this.feed = feed;
  }

  protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) {
    if (request.Method != HttpMethod.Get || request.RequestUri != uri || Interlocked.Increment(ref requests) != 1)
      throw new InvalidOperationException("Unexpected Adobe feed request: " + request.Method + " " + request.RequestUri);
    return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = new StringContent(feed) });
  }
}
'@

$client = [Net.Http.HttpClient]::new([AdobeFeedReplayHandler]::new($fixture.source, $fixture.feed))
& (Join-Path $PSScriptRoot 'OriginalRunnerStarting.ps1') -Context $Context -HttpClient $client
