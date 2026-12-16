# SPDX-License-Identifier: MIT

param ([Parameter(Mandatory)][Collections.IDictionary]$Context)

$fixture = Get-Content -LiteralPath (Join-Path $Context.RootPath 'fixture.json') -Raw | ConvertFrom-Json
if (!$fixture.provider) { return }

if (-not ('UnityHubReplayHandler' -as [type])) {
Add-Type -TypeDefinition @'
using System;
using System.Net;
using System.Net.Http;
using System.Threading;
using System.Threading.Tasks;

public sealed class UnityHubReplayHandler : HttpMessageHandler {
  private readonly Uri uri;
  private readonly string feed;
  private int requests;
  public int Requests => requests;

  public UnityHubReplayHandler(string uri, string feed) {
    this.uri = new Uri(uri);
    this.feed = feed;
  }

  protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token) {
    if (request.Method != HttpMethod.Get || request.RequestUri != uri || Interlocked.Increment(ref requests) != 1)
      throw new InvalidOperationException("Unexpected Unity Hub feed request: " + request.Method + " " + request.RequestUri);
    return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = new StringContent(feed) });
  }
}
'@
}

$handler = [UnityHubReplayHandler]::new($fixture.source, $fixture.feed)
$Context.Storage['UnityHubReplayHandler'] = $handler
$Context['HttpClient'] = [Net.Http.HttpClient]::new($handler)
