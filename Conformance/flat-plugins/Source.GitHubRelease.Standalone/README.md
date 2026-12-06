# Standalone GitHub Releases

This opted-in service binds `credential.token` and `github.release-http` and publishes `github.release`, a callback that takes one `owner/repository` string. It uses the same validator and latest-release reader as the existing source, with an explicit request callback instead of the default client. The transport sends a GET only to the official HTTPS latest-release endpoint and does not follow redirects. The existing `Source.GitHubRelease` runner hook and `Network.GitHub` token fallback are unchanged.

`Source.GitHubRelease` is the installed owner. The example presets use `Source.GitHubRelease.Standalone` only as the ID returned by `New-GitHubReleaseServiceDefinition`.

```powershell
$stage = ./Utilities/Testing/New-DumplingsPluginStage.ps1 -Destination ./Sandbox/standalone-releases -Plugin Source.GitHubRelease -IncludeCore
& (Join-Path $stage.FullName 'Import-Plugins.ps1') -Runtime
$presets = './Conformance/flat-plugins/Source.GitHubRelease.Standalone/Presets'
$catalog = @(
  New-DumplingsTokenCredentialDefinition
  New-GitHubReleaseHttpDefinition
  New-GitHubReleaseServiceDefinition
)
$definitions = @(Read-DumplingsPluginPreset -Path "$presets/releases.yaml" -Catalog $catalog)
$runtime = Start-DumplingsPluginRuntime -Plugin $definitions
try {
  $read = $runtime.Registry.Resolve('github.release', 'releases')
  # The next command sends a real, read-only HTTPS request.
  $release = & $read 'owner/repository'
} finally { $runtime.Dispose() }
```

The base preset reads `DUMPLINGS_RELEASE_TOKEN` from the process environment. Alternatively, apply `-PatchPath "$presets/local-yaml.patch.yaml"` after setting the example path to a dedicated local secret file. The anonymous patch is a separate alternative to the base, with no bearer token and no ambient fallback. Recompose the preset to switch backends; do not edit a running instance.

The trusted `-Send` override receives the request dictionary and optional `-SenderState`. The transport reuses one PowerShell session with a private runspace for the instance's lifetime and disposes it with the runtime. Each request drops its pipeline arguments, private error history and streams. The sender source runs there without caller closures or local functions; pass fixture state explicitly. These boundaries keep ordinary HTTP or sender failures out of the caller's error history. They do not sandbox trusted code or stop it from logging secrets. The [offline staged tests](../GitHubReleaseCredentialStage.Tests.ps1) use a mock sender throughout and do not contact GitHub.
