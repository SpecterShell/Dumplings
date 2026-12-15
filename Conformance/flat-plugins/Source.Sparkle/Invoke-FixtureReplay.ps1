#Requires -Version 7.6
# SPDX-License-Identifier: MIT

param (
  [Parameter(Mandatory)][string]$Repo,
  [string]$Stage
)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $Repo 'Core/Libraries/Framework.psm1')
    Import-Module (Join-Path $Repo 'Modules/Dumplings.Plugins/Plugins/Source.Core/Libraries/Source/SourceProvider.psm1')
Import-Module (Join-Path $Repo 'Core/Libraries/PluginRuntime.psm1')

if ($Stage) {
  $Modules = Join-Path $Stage 'Plugins'
  $PluginRoot = Join-Path $Modules 'Source.Sparkle'
  if (@(. (Join-Path $Stage 'Import-Plugins.ps1')).Count -ne 0) { throw 'Stage import emitted output.' }
  $stagedNames = @((Get-ChildItem -LiteralPath $Modules -Directory).Name | Sort-Object)
  if (($stagedNames -join ',') -cne 'Network.Http,Source.Core,Source.Sparkle') { throw 'Unexpected staged plugins.' }
} else {
  $Modules = Join-Path $Repo 'Modules'
  $PluginRoot = Join-Path $Modules 'Dumplings.Plugins/Plugins/Source.Sparkle'
  Import-Module (Join-Path $Modules 'Dumplings.Plugins/Plugins/Network.Http/Libraries/Networking/Http.psm1') -Global -ErrorAction Stop
}
$RuntimePath = Join-Path $PluginRoot 'Runtime.ps1'
if (!(Test-Path -LiteralPath $RuntimePath -PathType Leaf)) { throw 'The Sparkle runtime script was not found.' }
$Def = & $RuntimePath
$Def.Id = 'Source.Sparkle'
$PluginRuntime = Start-DumplingsPluginRuntime -Plugin @($Def)
if ($PluginRuntime.Realm.GetSyncHookSteps('providers:register').Length -ne 1) { throw 'The Sparkle lifecycle hook was not registered exactly once.' }

Add-Type -TypeDefinition @'
using System.Net;
using System.Net.Http;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

public sealed class AppcastFixtureHandler : HttpMessageHandler {
  public string Body { get; set; }
  public HttpStatusCode Status { get; set; } = HttpStatusCode.OK;
  public int Requests { get; private set; }
  public string LastRequest { get; private set; }
  public bool Disposed { get; private set; }

  protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token) {
    Requests++;
    LastRequest = request.Method + " " + request.RequestUri.AbsoluteUri;
    return Task.FromResult(new HttpResponseMessage(Status) {
      Content = new StringContent(Body, Encoding.UTF8, "application/xml")
    });
  }

  protected override void Dispose(bool disposing) {
    Disposed = true;
    base.Dispose(disposing);
  }
}
'@

function Assert-Rejected ([scriptblock]$Action, [string]$Message) {
  $ErrorActionPreference = 'Continue'
  try { & $Action } catch {
    if ($_.Exception.Message -notlike $Message -and $_.Exception.GetBaseException().Message -notlike $Message) { throw }
    return
  }
  throw "Expected an error matching '$Message'."
}

$Source = @{ Provider = 'sparkle-appcast'; Options = @{ Uri = 'https://download.mp3tag.de/versions.xml' } }
$TaskName = 'FlorianHeidenreich.Mp3tag'
$Registry = [Dumplings.Core.ProviderRegistry]::new()
$RunScope = [Dumplings.Core.ResourceScope]::new('Sparkle default service proof')
try {
  $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'providers:register' -Context @{ Registry = $Registry; Scope = $RunScope }
  $Registry.Seal()
  $Binding = Resolve-DumplingsTaskSource -Registry $Registry -TaskName $TaskName -Source $Source
  $DefaultClient = $Binding.Services['http']
  if ($DefaultClient -isnot [Net.Http.HttpClient] -or $DefaultClient.MaxResponseContentBufferSize -ne 1MB) { throw 'The default HTTP service is not bounded.' }
  $RunScope.Dispose()
  Assert-Rejected { $DefaultClient.CancelPendingRequests() } '*disposed*'
} finally {
  try { $RunScope.Dispose() } finally { $Registry.Dispose() }
}

$Handler = [AppcastFixtureHandler]::new()
$Registry = [Dumplings.Core.ProviderRegistry]::new()
$RunScope = [Dumplings.Core.ResourceScope]::new('Sparkle fixture replay')
try {
  $null = Invoke-DumplingsPluginHook -Runtime $PluginRuntime -Name 'providers:register' -Context @{ Registry = $Registry; Scope = $RunScope; HttpClient = ([Net.Http.HttpClient]::new($Handler)) }
  $Registry.Seal()
  foreach ($Uri in 'relative.xml', 'file:///local.xml', 'https://user:pass@example.invalid/feed', 'https://example.invalid/feed#fragment') {
    Assert-Rejected {
      Resolve-DumplingsTaskSource -Registry $Registry -TaskName $TaskName -Source @{ Provider = $Source.Provider; Options = @{ Uri = $Uri } }
    } '*absolute HTTP(S)*'
  }
  Assert-Rejected {
    Resolve-DumplingsTaskSource -Registry $Registry -TaskName $TaskName -Source @{ Provider = $Source.Provider; Options = @{ Uri = $Source.Options.Uri; Channel = 'stable' } }
  } '*single option*'
  if ($Handler.Requests -ne 0) { throw 'Source binding must not make HTTP requests.' }

  $Binding = Resolve-DumplingsTaskSource -Registry $Registry -TaskName $TaskName -Source $Source
  if ($Binding.ScriptPath -ne (Join-Path $PluginRoot 'Libraries/Read-Sparkle.ps1') -or $Binding.Services.Count -ne 1) { throw 'Unexpected source binding.' }
  $TaskScope = $RunScope.CreateChild($TaskName)
  try {
    $Fixtures = Join-Path $PSScriptRoot 'Fixtures'
    $Handler.Body = [IO.File]::ReadAllText((Join-Path $Fixtures 'Mp3tag.rss.xml'))
    $Rss = Invoke-DumplingsTaskSource -Binding $Binding -Scope $TaskScope
    $OldXml = [xml]$Handler.Body
    $Old = @($OldXml.rss.channel.item).Where({ $_.category -eq 'appcast' }, 'First')[0]
    $Selected = $Rss.Items.Where({ $_.Categories -contains 'appcast' }, 'First')[0]
    $LegacyVersion = $Old.enclosure.GetAttribute('version', 'http://www.mp3tag.de/xml-namespaces/appcast')
    $Candidate = [ordered]@{
      Version     = $Selected.Enclosures[0].Version
      X64         = $Selected.Enclosures[0].Url
      X86         = $Selected.Enclosures[0].Url.Replace('-x64', '')
      ReleaseTime = $Selected.Published | Get-Date -AsUTC -Format 'o'
    }
    if ($Candidate.Version -cne $LegacyVersion -or $Candidate.X64 -cne $Old.enclosure.url -or
      $Candidate.X86 -cne $Old.enclosure.url.Replace('-x64', '') -or
      $Candidate.ReleaseTime -cne ($Old.pubDate | Get-Date -AsUTC -Format 'o')) {
      throw 'Mp3tag candidate differs from the legacy task selection.'
    }
    if ($Handler.Requests -ne 1 -or $Handler.LastRequest -cne "GET $($Source.Options.Uri)") { throw 'Unexpected feed request.' }

    $Handler.Body = [IO.File]::ReadAllText((Join-Path $Fixtures 'Portable.atom.xml'))
    $Atom = Invoke-DumplingsTaskSource -Binding $Binding -Scope $TaskScope
    $Handler.Body = '<rss version="2.0"><channel/></rss>'
    $Empty = Invoke-DumplingsTaskSource -Binding $Binding -Scope $TaskScope
    if ($Empty.Items -isnot [array] -or $Empty.Items.Count) { throw 'Empty feeds must return an empty array.' }

    $Handler.Body = '<!DOCTYPE rss SYSTEM "https://example.invalid/external.dtd"><rss version="2.0"><channel/></rss>'
    Assert-Rejected { Invoke-DumplingsTaskSource -Binding $Binding -Scope $TaskScope } '*DTD*'
    $Handler.Body = '<rss version="2.0"><channel></rss>'
    Assert-Rejected { Invoke-DumplingsTaskSource -Binding $Binding -Scope $TaskScope } '*does not match the end tag*'
    $Handler.Body = '<rss version="2.0"><channel>' + ('x' * 1MB) + '</channel></rss>'
    Assert-Rejected { Invoke-DumplingsTaskSource -Binding $Binding -Scope $TaskScope } '*MaxCharactersInDocument*'
    $Handler.Body = '<feed xmlns="urn:example:not-atom"/>'
    Assert-Rejected { Invoke-DumplingsTaskSource -Binding $Binding -Scope $TaskScope } '*RSS 2.0 or Atom*'
    $Handler.Body = '<rss version="2.0"><channel><item><enclosure/></item></channel></rss>'
    Assert-Rejected { Invoke-DumplingsTaskSource -Binding $Binding -Scope $TaskScope } '*enclosure without a URL*'
    $Handler.Status = [Net.HttpStatusCode]::NotFound
    Assert-Rejected { Invoke-DumplingsTaskSource -Binding $Binding -Scope $TaskScope } '*404*'
    if ($Handler.Requests -ne 9) { throw 'A read made additional HTTP requests.' }
  } finally { $TaskScope.Dispose() }
  if ($Handler.Disposed) { throw 'The task scope disposed the borrowed client.' }
  if (Get-Module -All -Name PackageModule, InstallerParsers) { throw 'A parser or PackageModule bootstrap was loaded.' }
} finally {
  try { $RunScope.Dispose() } finally { $Registry.Dispose() }
}
if (!$Handler.Disposed) { throw 'The run scope did not dispose its client.' }
[ordered]@{ Rss = $Rss; Atom = $Atom; Candidate = $Candidate } | ConvertTo-Json -Depth 8 -Compress
