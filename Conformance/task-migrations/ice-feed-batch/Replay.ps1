#Requires -Version 7.6
<#
.SYNOPSIS
  Run the independently version-addressable publisher feeds through real Core offline.
.NOTES
  Evidence checked 2026-12-04. These are gaps in recorded releases, not proof of when the publisher posted notes. Each pair below lacked ReleaseNotes and now has an exact publisher entry.
  Tailscale: Log_20261020T191435Z.yaml (1.104.2) and Log_20261028T011407Z.yaml (1.104.4); https://tailscale.com/changelog/index.xml, full desktop title, distinct from Operator and container items.
  Delta: Log_20261119T122301Z.yaml (0.28.1) and Log_20261119T212641Z.yaml (0.28.2); https://delta.dev/docs/whats-in-the-latest, exact numeric h2 IDs and suffixed intra-version h2s.
  Slack: Log_20261029T221843Z.yaml (4.53.276) and Log_20261110T001540Z.yaml (4.53.287); https://slack.com/release-notes/windows/rss, full title with a parenthesized date and namespaced encoded body.
  GNU Octave: Log_20260530T122742Z.yaml (11.2.0) and Log_20260604T152437Z.yaml (11.3.0); https://octave.org/feed.xml, exact release-announcement titles.
  JProfiler: Log_20260617T171041Z.yaml (16.1.1) and Log_20260716T170828Z.yaml (16.2); https://www.ej-technologies.com/feeds/jprofiler, exact release titles and changelog anchors.
  Dynare: Log_20250626T230958Z.yaml (6.4) and Log_20251124T140858Z.yaml (6.5); https://www.dynare.org/feed.xml, exact Atom titles.
  ReNamer: Log_20250119T190530Z.yaml (7.7) and Log_20260908T154137Z.yaml (7.10); https://www.den4b.com/news.atom, exact product/title among other products. Its immediate date comes from the installer changelog and is not an Ice field.
  Haruna: Log_20260928T163925Z.yaml (1.8.1) and Log_20261118T141121Z.yaml (1.9.1); https://apps.kde.org/haruna/index.xml, exact release notices. The feed links out for detailed changes; this replay does not infer those changes from the linked series.
  The response bodies and installer bytes are synthetic. XML feed payloads are stored inside the temporary JSON fixture, not as results XML.
#>
[CmdletBinding()]
param ()

$ErrorActionPreference = 'Stop'
Import-Module powershell-yaml -RequiredVersion 0.4.12
. "$PSScriptRoot/Fixtures.ps1"
$repo = (Resolve-Path -LiteralPath "$PSScriptRoot/../../..").ProviderPath
$run = [IO.Directory]::CreateTempSubdirectory('Dumplings-Ice-Feed-').FullName
Write-Output "Ice feed replay evidence: $run"

function Write-FeedReference ($Project, $Id, $Version, $Installers, $HasReleaseLink) {
  $dir = (New-Item -ItemType Directory -Path "$Project/reference/manifests/$($Id.Substring(0, 1).ToLowerInvariant())/$($Id.Replace('.', '/'))/$Version" -Force).FullName
  $docs = @{
    "$Id.yaml"              = @{ ManifestType = 'version'; DefaultLocale = 'en-US' }
    "$Id.installer.yaml"    = @{ ManifestType = 'installer'; ReleaseDate = '2025-12-01'; Installers = @($Installers) }
    "$Id.locale.en-US.yaml" = @{
      ManifestType = 'defaultLocale'; PackageLocale = 'en-US'; Publisher = 'Offline fixture'; PackageName = $Id
      License = 'Proprietary'; ShortDescription = 'Offline release feed replay fixture.'; ReleaseNotes = 'Stale manifest notes.'
    }
  }
  if ($HasReleaseLink) { $docs["$Id.locale.en-US.yaml"].ReleaseNotesUrl = 'https://example.invalid/previous-release' }
  foreach ($name in $docs.Keys) {
    $document = $docs[$name]
    $document.PackageIdentifier = $Id
    $document.PackageVersion = $Version
    $document.ManifestVersion = '1.10.0'
    $document | ConvertTo-Yaml -OutFile (Join-Path $dir $name)
  }
}

function Get-FeedInputInventory ($Project) {
  foreach ($f in Get-ChildItem -LiteralPath "$Project/Tasks", "$Project/reference" -File -Force -Recurse | Sort-Object FullName) {
    "$($f.FullName)|$($f.LastWriteTimeUtc.Ticks)|$((Get-FileHash -LiteralPath $f.FullName).Hash)"
  }
}

function Assert-FeedNote ($Notes, $Marker) {
  if (!$Marker) {
    if ($Notes) { throw "Unexpected inherited or mismatched notes: $Notes" }
  } elseif ($Notes -cnotlike "*$Marker*" -or $Notes -match 'Wrong |Stale manifest|Older fixture|Unrelated download') { throw "Unexpected release notes: $Notes" }
  if ($Marker -eq 'New release fixture notes.' -and $Notes -like '*Recovered pending*' -or
    $Marker -eq 'Recovered pending fixture notes.' -and $Notes -like '*New release fixture*') { throw "Notes crossed releases: $Notes" }
}

function Assert-FeedManifest ($Project, $TaskName, $Id, $Version, $ExpectedInstallers, $ExpectedNotes, $ExpectedDate, $ExpectedLink, $CheckLink) {
  $dir = "$Project/Outputs/WinGet/$TaskName/offline-pub"
  $docs = @{}
  foreach ($file in Get-ChildItem -LiteralPath "$Project/Outputs/WinGet/$TaskName" -Filter '*.yaml' -File -Recurse) {
    $doc = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Yaml -Ordered
    if ($file.DirectoryName -ne [IO.Path]::GetFullPath($dir) -or $doc.PackageIdentifier -cne $Id -or $doc.PackageVersion -cne $Version) { throw "Wrong manifest identity: $file" }
    $docs[$doc.ManifestType] = $doc
  }
  if ($docs.Count -ne 3 -or $docs.version.DefaultLocale -cne 'en-US' -or $docs.defaultLocale.PackageLocale -cne 'en-US') { throw "Incomplete manifest set: $dir" }
  Assert-FeedNote $docs.defaultLocale.ReleaseNotes $ExpectedNotes
  if ($CheckLink -and $docs.defaultLocale.ReleaseNotesUrl -cne $ExpectedLink) { throw "Wrong release notes URL in $dir" }
  $seen = @(foreach ($entry in $docs.installer.Installers) {
      $type = $entry.InstallerType ?? $docs.installer.InstallerType
      $scope = $entry.Scope ?? $docs.installer.Scope
      $date = $entry.ReleaseDate ?? $docs.installer.ReleaseDate
      if ($date -is [datetime]) { $date = $date.ToString('yyyy-MM-dd') }
      if ($date -cne $ExpectedDate) { throw "Wrong release date at ${dir}: [$date] instead of [$ExpectedDate]" }
      "$($entry.Architecture)/$type/$scope|$($entry.InstallerUrl)|$($entry.InstallerSha256)"
    })
  $expected = @(foreach ($entry in $ExpectedInstallers) { "$($entry.Architecture)/$($entry.InstallerType)/$($entry.Scope)|$($entry.InstallerUrl)|$($entry.InstallerSha256)" })
  if (Compare-Object -ReferenceObject $expected -DifferenceObject $seen -CaseSensitive) { throw "Wrong dry installer identities or hashes: $dir" }
}

$snapshots = @{}
foreach ($phase in 'Initial', 'Backfill', 'WrongVersion') {
  $project = Join-Path $run $phase
  $hooks = (New-Item -ItemType Directory -Path "$project/Modules/Replay/Hooks" -Force).FullName
  Copy-Item -LiteralPath "$PSScriptRoot/WorkerStarting.ps1", "$PSScriptRoot/TaskCompleted.ps1" -Destination $hooks
  $null = & "$PSScriptRoot/../New-ReplayRunnerPreset.ps1" -Project $project -Plugin Task.Package, Content.Html, Content.Format
  $plan = [ordered]@{ Http = [ordered]@{}; Installers = [Collections.Generic.List[string]]::new() }
  $expected = @{}
  foreach ($name in $packages.Keys) {
    $p = $packages[$name]
    $id = $p.Id ?? $name
    $prior, $pending, $newer = $p.Versions
    $version = $phase -eq 'Initial' ? $pending : $newer
    $task = (New-Item -ItemType Directory -Path "$project/Tasks/$name" -Force).FullName
    Copy-Item -LiteralPath "$repo/Tasks/$name/Script.ps1", "$repo/Tasks/$name/Config.yaml", "$repo/Tasks/$name/Ice.ps1" -Destination $task
    $reference = @(Get-FixtureInstaller $name $prior)
    Write-FeedReference $project $id $prior $reference ([bool]$p.Link)
    if ($phase -eq 'Initial') {
      @{ StateFormat = 2; State = @{ Version = $prior; Installer = $reference; Locale = @() } } | ConvertTo-Yaml -OutFile "$task/Log_1.yaml"
    } else { $snapshots[$name] | ConvertTo-Yaml -OutFile "$task/Log_1.yaml" }
    $installers = @(Get-FixtureInstaller $name $version)
    $discovery = Get-FixtureDiscovery $name $version $installers
    foreach ($uri in $discovery.Keys) { $plan.Http[$uri] = $discovery[$uri] }
    $plan.Http[$p.Feed] = Get-FixtureFeed $name $phase
    foreach ($url in $installers.InstallerUrl) { $plan.Installers.Add($url) }
    $expected[$name] = @{ Id = $id; Version = $version; Installers = $installers; Discovery = @($discovery.Keys) }
  }
  $plan | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath "$project/http.json"
  @{ EnableWrite = $true; LocalRepoPath = "$project/reference"; WinGetOriginRepoOwner = 'offline'; WinGetOriginRepoName = 'offline-reference'; SkipInstallerAnalysis = $true; PowerShellModules = @('PowerHTML', 'powershell-yaml') } |
    ConvertTo-Yaml -OutFile "$project/Preference.yaml"
  $before = @(Get-FeedInputInventory $project)
  & "$PSHOME/pwsh" -NoProfile -NonInteractive -Command {
    param($Runner, $Project)
    $ErrorActionPreference = 'Stop'
    foreach ($key in 'DUMPLINGS_SECRET', 'GH_DUMPLINGS_TOKEN', 'GH_TOKEN', 'GITHUB_TOKEN', 'TG_BOT_TOKEN', 'MT_BOT_TOKEN', 'GITHUB_WORKSPACE', 'NO_PROXY') {
      Remove-Item -LiteralPath "Env:$key" -ErrorAction Ignore
    }
    $env:HTTP_PROXY = $env:HTTPS_PROXY = $env:ALL_PROXY = 'http://127.0.0.1:1'
    foreach ($dependency in 'PowerHTML', 'powershell-yaml') { if (!(Get-Module -Name $dependency -ListAvailable)) { throw "Offline replay needs $dependency." } }
    Set-Location -LiteralPath $Project
    $env:DUMPLINGS_ICE_FEED_ROOT = $PWD.Path
    & $Runner -PresetPath "$Project/Runner.yaml" -ThrottleLimit 1 -EnableSubmit -Dry *>&1 | Out-File -LiteralPath "$Project/runner.log" -Width 240
  } -args "$repo/Core/Index.ps1", $project
  if ($LASTEXITCODE) { throw "$phase Core failed. See $project/runner.log" }
  if (Compare-Object -ReferenceObject $before -DifferenceObject @(Get-FeedInputInventory $project) -CaseSensitive) { throw "$phase changed task state or reference manifests." }

  $errors = [Collections.Generic.List[string]]::new()
  foreach ($name in $packages.Keys) {
    try {
      $p = $packages[$name]
      $want = $expected[$name]
      $actual = Get-Content -LiteralPath "$project/$name.json" -Raw | ConvertFrom-Json -AsHashtable
      $requests = @($want.Discovery) + $p.Feed
      if ($phase -ne 'Initial') { $requests = @($p.Feed) + $requests }
      $fields = @('ReleaseNotes'; if ($p.Link) { 'ReleaseNotesUrl' }; if ($p.Dated) { 'ReleaseTime' })
      $missing = if ($phase -ne 'Backfill') { $fields }
      if ($actual.Outcome -cne 'Succeeded' -or $actual.Denied.Count -or ($actual.Requests -join '|') -cne ($requests -join '|') -or
        $actual.Ice.Target.PackageIdentifier -cne $want.Id -or $actual.Ice.Target.PackageVersion -cne $want.Version -or
        $actual.Ice.Target.SourceVersion -cne $want.Version -or $actual.Ice.Target.PackageLocale -cne 'en-US' -or $actual.Ice.RetryRuns -ne 3 -or
        (($actual.Ice.MissingFields | Sort-Object) -join '|') -cne (($missing | Sort-Object) -join '|')) { throw 'Unexpected task outcome, lookup trace, or pending fields.' }

      $note = if ($phase -eq 'Backfill') { 'New release fixture notes.' }
      $date = if ($phase -eq 'Backfill' -and $p.Dated) { '2026-12-04' } else { $p.DiscoveryDate }
      $link = if ($phase -eq 'Backfill' -and $p.Link) { "$($p.Link)$($want.Version)" }
      Assert-FeedManifest -Project $project -TaskName $name -Id $want.Id -Version $want.Version -ExpectedInstallers $want.Installers -ExpectedNotes $note -ExpectedDate $date -ExpectedLink $link -CheckLink ([bool]$p.Link)
      if ($phase -eq 'Backfill') {
        $delivery = $actual.Deliveries | Select-Object -First 1
        $pending = $p.Versions[1]
        if ($actual.Deliveries.Count -ne 1 -or $delivery.Outcome -cne 'DryRun' -or $delivery.Target.PackageIdentifier -cne $want.Id -or
          $delivery.Target.PackageVersion -cne $pending -or $delivery.Target.SourceVersion -cne $pending -or $delivery.Target.PackageLocale -cne 'en-US') { throw 'Expected a single real dry delivery for the pending release.' }
        Assert-FeedNote $delivery.Values.ReleaseNotes 'Recovered pending fixture notes.'
        if ($p.Link -and $delivery.Values.ReleaseNotesUrl -cne "$($p.Link)$pending") { throw 'Wrong deferred notes link.' }
        if ($p.Dated -and [datetimeoffset]$delivery.Values.ReleaseTime -ne [datetimeoffset]'2026-12-02T22:30:00Z') { throw 'Wrong deferred release time.' }
      } elseif ($actual.Deliveries.Count) { throw 'Unexpected deferred delivery.' }
      if ($phase -eq 'Initial') { $snapshots[$name] = [ordered]@{ StateFormat = 2; State = $actual.State; IceSnapshot = $actual.Ice } }
      Write-Output "Passed $phase / $name ($($want.Version), three dry manifests)."
    } catch { $errors.Add("${phase} / ${name}: $($_.Exception.Message) [$project]") }
  }
  if ($errors.Count) { throw ($errors -join [Environment]::NewLine) }
}
