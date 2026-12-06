// SPDX-License-Identifier: MIT
using System;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

public sealed class SquirrelReleasesFixtureHandler : HttpMessageHandler
{
  private readonly Uri uri;
  private readonly string feed;
  private int requests;
  public int Requests => requests;
  public HttpStatusCode Status { get; set; } = HttpStatusCode.OK;
  public bool Utf16WithBom { get; set; }
  public bool IsDisposed { get; private set; }

  public SquirrelReleasesFixtureHandler(string uri, string feed)
  {
    this.uri = new Uri(uri);
    this.feed = feed;
  }

  protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token)
  {
    if (request.Method != HttpMethod.Get || request.RequestUri != uri || Interlocked.Increment(ref requests) != 1)
      throw new InvalidOperationException("Unexpected Squirrel RELEASES request: " + request.Method + " " + request.RequestUri);
    HttpContent content = Utf16WithBom
      ? new ByteArrayContent(Encoding.Unicode.GetPreamble().Concat(Encoding.Unicode.GetBytes(feed)).ToArray())
      : new StringContent(feed, Encoding.UTF8, "text/plain");
    return Task.FromResult(new HttpResponseMessage(Status) { Content = content });
  }

  protected override void Dispose(bool disposing)
  {
    IsDisposed = true;
    base.Dispose(disposing);
  }
}
