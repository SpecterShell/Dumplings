// SPDX-License-Identifier: MIT
using System;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

public sealed class GiteeReleaseFixtureHandler : HttpMessageHandler
{
  private readonly Uri uri;
  private readonly string feed;
  private int requests;
  public int Requests => requests;
  public HttpStatusCode Status { get; set; } = HttpStatusCode.OK;
  public bool IsDisposed { get; private set; }

  public GiteeReleaseFixtureHandler(string uri, string feed)
  {
    this.uri = new Uri(uri);
    this.feed = feed;
  }

  protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token)
  {
    if (request.Method != HttpMethod.Get || request.RequestUri != uri || Interlocked.Increment(ref requests) != 1
        || request.Headers.Authorization?.Scheme != "Bearer"
        || request.Headers.Authorization.Parameter != "offline-gitee-test-token")
      throw new InvalidOperationException("Unexpected Gitee release request: " + request.Method + " " + request.RequestUri);
    var response = new HttpResponseMessage(Status) {
      Content = new StringContent(feed, Encoding.UTF8, "application/json")
    };
    if (Status == HttpStatusCode.Redirect)
      response.Headers.Location = new Uri("https://unexpected.example.invalid/redirect");
    return Task.FromResult(response);
  }

  protected override void Dispose(bool disposing)
  {
    IsDisposed = true;
    base.Dispose(disposing);
  }
}
