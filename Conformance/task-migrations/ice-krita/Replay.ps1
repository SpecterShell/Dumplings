#Requires -Version 7.6
<#
.SYNOPSIS
  Replay Krita's two locale registrations and full WinGet dry manifests through Core.
.NOTES
  Evidence checked 2026-12-04. Log_20260729T185927Z.yaml (5.3.3) and Log_20260916T081031Z.yaml (5.3.4) have English notes but no Chinese notes; both exact release posts now appear in https://krita.org/zh-cn/index.xml. The 5.3.2.1 log records the original URL precedence with both feeds present. https://krita.org/en/download/ publishes a date beside the Windows download. Both feeds distinguish longer patch numbers and Android-only announcements. This evidence does not establish when translations were published.
  The fixtures use synthetic dates and notes to distinguish immediate page dates, English publication dates, and Chinese timestamps. Installer content and the PE version observation are frozen at their I/O boundary. No installer is executed.
#>
[CmdletBinding()]
param ()

$ErrorActionPreference = 'Stop'
Import-Module powershell-yaml -RequiredVersion 0.4.12
$repo = (Resolve-Path -LiteralPath "$PSScriptRoot/../../..").ProviderPath
$feedSupport = "$PSScriptRoot/../ice-feed-batch"
$prior = '5.3.2'
$pending = '5.3.3'
$newer = '5.3.4'
$downloads = 'https://krita.org/en/download/'
$feed = [ordered]@{ 'en-US' = 'https://krita.org/en/index.xml'; 'zh-CN' = 'https://krita.org/zh-cn/index.xml' }
$notesEn = @{ Pending = 'Pending English fixture notes.'; New = 'New English fixture notes.' }
$notesZh = @{ Pending = "`u{5F85}`u{8865}`u{4E2D}`u{6587}`u{8BF4}`u{660E}"; New = "`u{65B0}`u{7248}`u{4E2D}`u{6587}`u{8BF4}`u{660E}" }
$cases = [ordered]@{
  BothMissing    = @{ Version = $pending; English = @(); Chinese = @(); Deliveries = @() }
  DualBackfill   = @{
    Version = $newer; English = 'New', 'Pending'; Chinese = 'New', 'Pending'; Deliveries = 'en-US', 'zh-CN'
    PageDate = 'Thursday, 17 September 2026'; Date = '2026-09-17'
  }
  ChineseMissing = @{ Version = $newer; English = @('New'); Chinese = @('Pending'); Deliveries = @('zh-CN'); Date = '2026-09-15' }
  EnglishMissing = @{ Version = $newer; English = @(); Chinese = @('New'); Deliveries = @() }
}

function Get-KritaArticle ($Version, $Locale) {
  $segment = $Locale -ceq 'en-US' ? 'en' : 'zh-cn'
  "https://krita.org/$segment/posts/2026/krita-$Version-released/"
}

function Get-KritaFixtureFeed ($Locale, $Entries, $TargetVersion) {
  $items = foreach ($version in "${TargetVersion}.9", "${pending}.9", $TargetVersion) {
    $wrongTitle = if ($Locale -ceq 'en-US') { "Krita $version Released!" } else { "Krita $version `u{6B63}`u{5F0F}`u{7248}`u{5DF2}`u{7ECF}`u{63A8}`u{51FA}" }
    if ($version -ceq $TargetVersion) { $wrongTitle += ' (Android-only)' }
    "<item><title>$wrongTitle</title><description>Wrong version or platform.</description></item>"
  }
  foreach ($entry in $Entries) {
    $version = $entry -ceq 'Pending' ? $pending : $newer
    $title = if ($Locale -ceq 'en-US') { "Krita $version Released!" } else { "Krita $version `u{6B63}`u{5F0F}`u{7248}`u{5DF2}`u{7ECF}`u{63A8}`u{51FA}" }
    $cutoff = $Locale -ceq 'en-US' ? 'download' : "`u{4E0B}`u{8F7D}"
    $note = $Locale -ceq 'en-US' ? $notesEn[$entry] : $notesZh[$entry]
    $stamp = if ($Locale -ceq 'zh-CN') { 'Fri, 18 Sep 2026 00:00:00 GMT' }
    elseif ($entry -ceq 'Pending') { 'Wed, 29 Jul 2026 00:30:00 +0200' } else { 'Wed, 16 Sep 2026 00:30:00 +0200' }
    $items += "<item><title>$title</title><link>$(Get-KritaArticle $version $Locale)</link><pubDate>$stamp</pubDate><description><![CDATA[<p>$note</p><h2 id='$cutoff-$version'>Downloads</h2><p>Exclude installer links.</p>]]></description></item>"
  }
  "<fixture kind='rss'>$($items -join '')</fixture>"
}

function Write-KritaReference ($Project) {
  $dir = (New-Item -ItemType Directory -Path "$Project/reference/manifests/k/KDE/Krita/$prior.0" -Force).FullName
  $docs = [ordered]@{
    'KDE.Krita.yaml'              = @{ ManifestType = 'version'; DefaultLocale = 'en-US' }
    'KDE.Krita.installer.yaml'    = @{
      ManifestType = 'installer'; InstallerType = 'nullsoft'; Scope = 'machine'; ReleaseDate = '2026-05-27'
      Installers = @(@{ Architecture = 'x64'; InstallerUrl = "https://downloads.example.invalid/krita/$prior/setup.exe"; InstallerSha256 = '0' * 64 })
    }
    'KDE.Krita.locale.en-US.yaml' = @{
      ManifestType = 'defaultLocale'; PackageLocale = 'en-US'; Publisher = 'KDE'; PackageName = 'Krita'
      License = 'GPL-3.0-or-later'; ShortDescription = 'Frozen Krita manifest fixture.'
    }
    'KDE.Krita.locale.zh-CN.yaml' = @{ ManifestType = 'locale'; PackageLocale = 'zh-CN'; Description = 'Chinese fixture locale.' }
    'KDE.Krita.locale.de-DE.yaml' = @{ ManifestType = 'locale'; PackageLocale = 'de-DE'; Description = 'Third locale for broad URL parity.' }
  }
  foreach ($name in $docs.Keys) {
    $doc = $docs[$name]
    $doc.PackageIdentifier = 'KDE.Krita'
    $doc.PackageVersion = "$prior.0"
    $doc.ManifestVersion = '1.10.0'
    if ($doc.PackageLocale) { $doc.ReleaseNotes = 'Stale fixture notes.'; $doc.ReleaseNotesUrl = 'https://example.invalid/old-release' }
    $doc | ConvertTo-Yaml -OutFile (Join-Path $dir $name)
  }
}

function Get-KritaInputInventory ($Project) {
  foreach ($f in Get-ChildItem -LiteralPath "$Project/Tasks", "$Project/reference" -File -Force -Recurse | Sort-Object FullName) {
    "$($f.FullName)|$($f.LastWriteTimeUtc.Ticks)|$((Get-FileHash -LiteralPath $f.FullName).Hash)"
  }
}

function Assert-KritaManifestSet ($Project, $Case, $Url) {
  $version = "$($Case.Version).0"
  $path = [IO.Path]::GetFullPath("$Project/Outputs/WinGet/KDE.Krita/offline-pub")
  $docs = @{}
  foreach ($f in Get-ChildItem -LiteralPath "$Project/Outputs" -Filter '*.yaml' -File -Recurse) {
    $doc = Get-Content -LiteralPath $f.FullName -Raw | ConvertFrom-Yaml -Ordered
    if ($f.DirectoryName -ne $path -or $doc.PackageIdentifier -cne 'KDE.Krita' -or $doc.PackageVersion -cne $version) { throw "Wrong dry manifest identity: $f" }
    $docs[$f.Name] = $doc
  }
  if ($docs.Count -ne 5 -or $docs['KDE.Krita.yaml'].DefaultLocale -cne 'en-US') { throw "Incomplete dry manifest set: $path" }
  $digest = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes("fixture:$Url")))
  $installer = $docs['KDE.Krita.installer.yaml']
  $entry = @($installer.Installers)
  $date = $entry[0].ReleaseDate ?? $installer.ReleaseDate
  if ($date -is [datetime]) { $date = $date.ToString('yyyy-MM-dd') }
  if ($entry.Count -ne 1 -or $entry[0].Architecture -cne 'x64' -or $entry[0].InstallerSha256 -cne $digest -or $entry[0].InstallerUrl -cne $Url -or $date -cne $Case.Date) {
    throw "Unexpected installer identity, hash, or release date [$date] in $path"
  }

  $englishLink = 'New' -in $Case.English ? (Get-KritaArticle $Case.Version 'en-US') : 'https://krita.org/en/release-history/'
  $chineseLink = 'https://krita.org/zh-cn/release-history/'
  if ('New' -in $Case.Chinese) { $englishLink = $chineseLink = Get-KritaArticle $Case.Version 'zh-CN' }
  foreach ($locale in 'en-US', 'zh-CN', 'de-DE') {
    $doc = $docs["KDE.Krita.locale.$locale.yaml"]
    $note = switch ($locale) {
      'en-US' { if ('New' -in $Case.English) { $notesEn.New } }
      'zh-CN' { if ('New' -in $Case.Chinese) { $notesZh.New } }
    }
    $link = $locale -ceq 'zh-CN' ? $chineseLink : $englishLink
    if ($doc.PackageLocale -cne $locale -or $doc.ReleaseNotes -cne $note -or $doc.ReleaseNotesUrl -cne $link) {
      throw "Unexpected $locale notes or URL precedence in $path"
    }
  }
}

$run = [IO.Directory]::CreateTempSubdirectory('Dumplings-Ice-Krita-').FullName
Write-Output "Krita Ice replay evidence: $run"
$snapshot = $null
foreach ($name in $cases.Keys) {
  $case = $cases[$name]
  $project = Join-Path $run $name
  $hooks = (New-Item -ItemType Directory -Path "$project/Modules/Replay/Hooks" -Force).FullName
  Copy-Item -LiteralPath "$feedSupport/WorkerStarting.ps1" -Destination "$hooks/FeedWorker.ps1"
  Copy-Item -LiteralPath "$feedSupport/TaskCompleted.ps1", "$PSScriptRoot/WorkerStarting.ps1" -Destination $hooks
  $null = & "$PSScriptRoot/../New-ReplayRunnerPreset.ps1" -Project $project -Plugin Task.Package, Content.Html, Content.Format
  $task = (New-Item -ItemType Directory -Path "$project/Tasks/KDE.Krita" -Force).FullName
  foreach ($file in 'Config.yaml', 'Script.ps1', 'Ice.ps1', 'Read-ReleaseItem.ps1') { Copy-Item -LiteralPath "$repo/Tasks/KDE.Krita/$file" -Destination $task }
  Write-KritaReference $project
  if ($snapshot) { $snapshot | ConvertTo-Yaml -OutFile "$task/Log_1.yaml" }
  else { @{ StateFormat = 2; State = @{ Version = $prior; RealVersion = "$prior.0"; Installer = @(@{ InstallerUrl = "https://downloads.example.invalid/krita/$prior/setup.exe" }); Locale = @() } } | ConvertTo-Yaml -OutFile "$task/Log_1.yaml" }

  $url = "https://downloads.example.invalid/krita/$($case.Version)/setup.exe"
  $pageDate = if ($case.PageDate) { "<p>Released on: $($case.PageDate) | Release Notes</p>" }
  $http = [ordered]@{
    $downloads     = @{ Content = "<h1>Download Krita $($case.Version)</h1>$pageDate<div id='windows-download'><a href='$url'>Windows Installer</a></div>" }
    $feed['en-US'] = Get-KritaFixtureFeed 'en-US' $case.English $case.Version
    $feed['zh-CN'] = Get-KritaFixtureFeed 'zh-CN' $case.Chinese $case.Version
  }
  @{ Http = $http; Installers = @($url); Binary = @{ Url = $url; Version = "$($case.Version).0" } } | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath "$project/http.json"
  @{ EnableWrite = $true; LocalRepoPath = "$project/reference"; WinGetOriginRepoOwner = 'offline'; WinGetOriginRepoName = 'offline-reference'; SkipInstallerAnalysis = $true; PowerShellModules = @('PowerHTML', 'powershell-yaml') } |
    ConvertTo-Yaml -OutFile "$project/Preference.yaml"
  $before = @(Get-KritaInputInventory $project)
  & "$PSHOME/pwsh" -NoProfile -NonInteractive -Command {
    param($Runner, $Project)
    $ErrorActionPreference = 'Stop'
    foreach ($key in 'DUMPLINGS_SECRET', 'GH_DUMPLINGS_TOKEN', 'GH_TOKEN', 'GITHUB_TOKEN', 'TG_BOT_TOKEN', 'MT_BOT_TOKEN', 'GITHUB_WORKSPACE', 'NO_PROXY') { Remove-Item -LiteralPath "Env:$key" -ErrorAction Ignore }
    $env:HTTP_PROXY = $env:HTTPS_PROXY = $env:ALL_PROXY = 'http://127.0.0.1:1'
    foreach ($dependency in 'PowerHTML', 'powershell-yaml') { if (!(Get-Module -Name $dependency -ListAvailable)) { throw "Offline replay needs $dependency." } }
    Set-Location -LiteralPath $Project
    $env:DUMPLINGS_ICE_FEED_ROOT = $PWD.Path
    & $Runner -PresetPath "$Project/Runner.yaml" -Name KDE.Krita -ThrottleLimit 1 -EnableSubmit -Dry *>&1 | Out-File -LiteralPath "$Project/runner.log" -Width 240
  } -args "$repo/Core/Index.ps1", $project
  if ($LASTEXITCODE) { throw "$name Core failed. See $project/runner.log" }
  if (Compare-Object -ReferenceObject $before -DifferenceObject @(Get-KritaInputInventory $project) -CaseSensitive) { throw "$name changed task state or reference manifests." }

  $actual = Get-Content -LiteralPath "$project/KDE.Krita.json" -Raw | ConvertFrom-Json -AsHashtable
  $requests = @($downloads, 'Krita installer download', 'Krita installer version read') + @($feed.Values)
  if ($snapshot) { $requests = @($feed.Values) + $requests }
  if ($actual.Outcome -cne 'Succeeded' -or $actual.Denied.Count -or ($actual.Requests -join '|') -cne ($requests -join '|') -or
    (@($actual.Ice | ForEach-Object { $_.Target.PackageLocale }) -join '|') -cne 'en-US|zh-CN') { throw "$name has an unexpected task outcome, request trace, or registration order. See $project" }

  foreach ($registration in $actual.Ice) {
    $english = $registration.Target.PackageLocale -ceq 'en-US'
    $fields = if ($english) { 'ReleaseTime', 'ReleaseNotes' } else { 'ReleaseNotes' }
    $missing = @(
      if ($english -and !$case.Date) { 'ReleaseTime' }
      if (($english -and 'New' -notin $case.English) -or (!$english -and 'New' -notin $case.Chinese)) { 'ReleaseNotes' }
    )
    if ($registration.Target.PackageIdentifier -cne 'KDE.Krita' -or $registration.Target.PackageVersion -cne "$($case.Version).0" -or
      $registration.Target.SourceVersion -cne $case.Version -or $registration.RetryRuns -ne 3 -or
      ($registration.Fields -join '|') -cne ($fields -join '|') -or ($registration.MissingFields -join '|') -cne ($missing -join '|')) {
      throw "$name registered the wrong fields or release identity. See $project"
    }
  }
  if (($actual.Deliveries.Target.PackageLocale -join '|') -cne ($case.Deliveries -join '|')) { throw "$name tried to deliver the wrong locales. See $project" }
  foreach ($delivery in $actual.Deliveries) {
    $english = $delivery.Target.PackageLocale -ceq 'en-US'
    $expectedNotes = $english ? $notesEn.Pending : $notesZh.Pending
    if ($delivery.Outcome -cne 'DryRun' -or $delivery.Target.PackageVersion -cne "$pending.0" -or $delivery.Target.SourceVersion -cne $pending -or
      $delivery.Values.ReleaseNotes -cne $expectedNotes -or $delivery.Values.Count -ne ($english ? 2 : 1) -or
      ($english -and [datetimeoffset]$delivery.Values.ReleaseTime -ne [datetimeoffset]'2026-07-28T22:30:00Z')) {
      throw "$name did not hand the correct locale notes and date to real dry delivery. See $project"
    }
  }
  Assert-KritaManifestSet -Project $project -Case $case -Url $url
  if (!$snapshot) { $snapshot = [ordered]@{ StateFormat = 2; State = $actual.State; IceSnapshot = $actual.Ice } }
  Write-Output "Passed $name (five dry manifests, $($actual.Deliveries.Count) dry deliveries)."
}
