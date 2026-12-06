// SPDX-License-Identifier: MIT
using System;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

public sealed class CodebergReleaseFixtureHandler : HttpMessageHandler
{
  private readonly Uri uri;
  private readonly string feed;
  private int requests;
  public int Requests => requests;
  public HttpStatusCode Status { get; set; } = HttpStatusCode.OK;
  public bool IsDisposed { get; private set; }

  public CodebergReleaseFixtureHandler(string uri, string feed)
  {
    this.uri = new Uri(uri);
    this.feed = feed;
  }

  protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token)
  {
    if (request.Method != HttpMethod.Get || request.RequestUri != uri || Interlocked.Increment(ref requests) != 1)
      throw new InvalidOperationException("Unexpected Codeberg release request: " + request.Method + " " + request.RequestUri);
    return Task.FromResult(new HttpResponseMessage(Status) {
      Content = new StringContent(feed, Encoding.UTF8, "application/json")
    });
  }

  protected override void Dispose(bool disposing)
  {
    IsDisposed = true;
    base.Dispose(disposing);
  }
}
