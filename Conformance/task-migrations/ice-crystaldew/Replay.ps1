#Requires -Version 7.6
<#
.SYNOPSIS
  Run all ten CrystalDewWorld edition tasks through the real Core dry manifest pipeline.
.NOTES
  Checked 2026-12-04: https://crystalmark.info/en/download/ groups separate installer links beneath each exact product release. The publisher's CrystalDiskInfoInstaller{,Aoi,KureiKei,Shizuku} redirects name 9.9.5 files; CrystalDiskMarkInstaller{,Aoi,Shizuku} names 9.0.3; CrystalMarkRetroInstaller{,Aoi,Shizuku} names 2.1.0. The edition suffixes match the accepted WinGet installer manifests. Only headers and pages were read, not installer bodies.
  Both language histories have exact dated sections; the Japanese Retro history mixes dated h2 and h3. CrystalDiskInfo 9.9.4/9.9.5, CrystalDiskMark 9.0.1/9.0.2 (missing one or both locales in repository logs), and CrystalMark Retro 2.0.7/2.1.0 have recoverable gaps. The shared histories include edition-marked notes, e.g. CrystalDiskMark 9.0.0 Aoi/Shizuku themes, CrystalDiskInfo 8.3.2 Kurei Kei theme, and Retro 2.0.6 Shizuku theme. This does not establish the dates when missing notes became visible.
  Fixtures preserve history heading structure and real installer naming/architecture contracts. Notes, RSS timestamps and installer bytes are synthetic. SourceForge publication dates remain edition-specific and are never copied from the product histories.
#>
[CmdletBinding()]
param ()

$ErrorActionPreference = 'Stop'
Import-Module powershell-yaml -RequiredVersion 0.4.12
. "$PSScriptRoot/Fixtures.ps1"
$repo = (Resolve-Path -LiteralPath "$PSScriptRoot/../../..").ProviderPath
$support = "$PSScriptRoot/../ice-feed-batch"
$run = [IO.Directory]::CreateTempSubdirectory('Dumplings-Ice-CrystalDew-').FullName
Write-Output "CrystalDewWorld Ice evidence: $run"
$phaseVersion = @{ Initial = 1; Backfill = 2; WrongVersion = 2; UnverifiedAsset = 2 }

function Write-CrystalReference ($Project, $Name, $Version, $Asset) {
  $dir = (New-Item -ItemType Directory -Path "$Project/reference/manifests/c/$($Name.Replace('.', '/'))/$Version" -Force).FullName
  $docs = @{
    "$Name.yaml"              = @{ ManifestType = 'version'; DefaultLocale = 'en-US' }
    "$Name.installer.yaml"    = @{
      ManifestType = 'installer'; InstallerType = 'inno'; Scope = 'machine'; ReleaseDate = '2025-01-01'
      Installers = @(foreach ($arch in 'x86', 'x64', 'arm64') { @{ Architecture = $arch; InstallerUrl = $Asset.Url; InstallerSha256 = Get-CrystalFixtureHash $Asset.Url } })
    }
    "$Name.locale.en-US.yaml" = @{
      ManifestType = 'defaultLocale'; PackageLocale = 'en-US'; Publisher = 'Crystal Dew World'; PackageName = $Name
      License = 'MIT'; ShortDescription = 'Crystal Dew World dry replay fixture.'; ReleaseNotes = 'Stale English fixture notes.'
    }
    "$Name.locale.ja-JP.yaml" = @{ ManifestType = 'locale'; PackageLocale = 'ja-JP'; Description = 'Japanese fixture locale.'; ReleaseNotes = 'Stale Japanese fixture notes.' }
  }
  foreach ($file in $docs.Keys) {
    $doc = $docs[$file]
    $doc.PackageIdentifier = $Name
    $doc.PackageVersion = $Version
    $doc.ManifestVersion = '1.10.0'
    $doc | ConvertTo-Yaml -OutFile (Join-Path $dir $file)
  }
}

function Get-CrystalInputInventory ($Project) {
  foreach ($f in Get-ChildItem -LiteralPath "$Project/Tasks", "$Project/reference" -File -Force -Recurse | Sort-Object FullName) {
    "$($f.FullName)|$($f.LastWriteTimeUtc.Ticks)|$((Get-FileHash -LiteralPath $f.FullName).Hash)"
  }
}

function Assert-CrystalNote ($Text, $Language, $Label, $Edition) {
  if (!$Label) {
    if ($Text) { throw "Unexpected notes: $Text" }
    return
  }
  $expected = "${Language} $Label common fix." + "`n- ${Language} $Label $Edition fix. [$($editionLabels[$Edition])]"
  if ($Text -and $Text.ReplaceLineEndings("`n") -ceq $expected) { return }
  throw "Expected exact $Edition notes [$expected], found [$Text]"
}

function Assert-CrystalManifestSet ($Project, $Name, $Version, $Asset, $Date, $Label, $Edition) {
  $dir = [IO.Path]::GetFullPath("$Project/Outputs/WinGet/$Name/offline-pub")
  $docs = @{}
  foreach ($f in Get-ChildItem -LiteralPath "$Project/Outputs/WinGet/$Name" -Filter '*.yaml' -File -Recurse) {
    $doc = Get-Content -LiteralPath $f.FullName -Raw | ConvertFrom-Yaml -Ordered
    if ($f.DirectoryName -ne $dir -or $doc.PackageIdentifier -cne $Name -or $doc.PackageVersion -cne $Version) { throw "Wrong manifest identity: $f" }
    $docs[$f.Name] = $doc
  }
  if ($docs.Count -ne 4 -or $docs["$Name.yaml"].DefaultLocale -cne 'en-US') { throw "Incomplete manifest set: $dir" }
  $installer = $docs["$Name.installer.yaml"]
  if ((($installer.Installers.Architecture | Sort-Object) -join ',') -cne 'arm64,x64,x86') { throw "Wrong architectures: $dir" }
  foreach ($entry in $installer.Installers) {
    $dateValue = $entry.ReleaseDate ?? $installer.ReleaseDate
    if ($dateValue -is [datetime]) { $dateValue = $dateValue.ToString('yyyy-MM-dd') }
    if ($entry.InstallerUrl -cne $Asset.Url -or $entry.InstallerSha256 -cne (Get-CrystalFixtureHash $Asset.Url) -or $dateValue -cne $Date -or
      ($entry.InstallerType ?? $installer.InstallerType) -cne 'inno' -or ($entry.Scope ?? $installer.Scope) -cne 'machine') { throw "Wrong edition URL, hash, or RSS date in $dir" }
  }
  foreach ($locale in 'en-US', 'ja-JP') {
    $doc = $docs["$Name.locale.$locale.yaml"]
    if ($doc.PackageLocale -cne $locale) { throw "Wrong locale in $dir" }
    Assert-CrystalNote -Text $doc.ReleaseNotes -Language $locale.Substring(0, 2) -Label $Label -Edition $Edition
  }
}

$snapshots = @{}
foreach ($phase in 'Initial', 'Backfill', 'WrongVersion', 'UnverifiedAsset') {
  $project = Join-Path $run $phase
  $hooks = (New-Item -ItemType Directory -Path "$project/Modules/Replay/Hooks" -Force).FullName
  Copy-Item -LiteralPath "$support/WorkerStarting.ps1", "$PSScriptRoot/TaskCompleted.ps1" -Destination $hooks
  Copy-Item -LiteralPath "$support/TaskCompleted.ps1" -Destination "$hooks/FeedTaskCompleted.ps1"
  $null = & "$PSScriptRoot/../New-ReplayRunnerPreset.ps1" -Project $project -Plugin Task.Package, Task.Simple, Content.Html, Content.Format
  $tasksPath = (New-Item -ItemType Directory -Path "$project/Tasks" -Force).FullName
  Copy-Item -LiteralPath "$repo/Tasks/#CrystalDewWorld" -Destination $tasksPath -Recurse
  $http = [ordered]@{}
  $urls = [Collections.Generic.List[string]]::new()
  foreach ($product in $families.Keys) {
    $version = $families[$product].Versions[$phaseVersion[$phase]]
    $slug = $product.ToLowerInvariant()
    $http["https://sourceforge.net/projects/$slug/rss?path="] = Get-CrystalFixtureRss $product $version $phase
    foreach ($lang in 'en', 'ja') {
      if ($phase -ne 'UnverifiedAsset') { $http["https://crystalmark.info/$lang/software/$slug/$slug-history/"] = Get-CrystalFixtureHistory $product $lang $phase }
    }
  }
  $expected = @{}
  foreach ($name in $tasks.Keys) {
    $p = $tasks[$name]
    $version = $families[$p.Product].Versions[$phaseVersion[$phase]]
    $prior = $families[$p.Product].Versions[0]
    $task = (New-Item -ItemType Directory -Path "$tasksPath/$name").FullName
    Copy-Item -LiteralPath "$repo/Tasks/$name/Config.yaml", "$repo/Tasks/$name/Script.ps1" -Destination $task
    $reference = Get-CrystalFixtureAsset $p.Product $prior $p.Edition
    Write-CrystalReference $project $name $prior $reference
    if ($phase -cin 'Initial', 'UnverifiedAsset') {
      @{ StateFormat = 2; State = @{ Version = $prior; Installer = @(@{ InstallerUrl = $reference.Url }); Locale = @() } } | ConvertTo-Yaml -OutFile "$task/Log_1.yaml"
    } else { $snapshots[$name] | ConvertTo-Yaml -OutFile "$task/Log_1.yaml" }
    $suffix = $phase -ceq 'UnverifiedAsset' ? 'Legacy' : ''
    $asset = Get-CrystalFixtureAsset $p.Product $version $p.Edition $suffix
    $urls.Add($asset.Url)
    $expected[$name] = @{ Asset = $asset; Version = $version; Date = ($suffix -or $p.Edition -ceq 'Standard') ? '2026-12-01' : '2026-12-02' }
  }
  @{ Http = $http; Installers = $urls } | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath "$project/http.json"
  @{ EnableWrite = $true; LocalRepoPath = "$project/reference"; WinGetOriginRepoOwner = 'offline'; WinGetOriginRepoName = 'offline-reference'; SkipInstallerAnalysis = $true; PowerShellModules = @('PowerHTML', 'powershell-yaml') } |
    ConvertTo-Yaml -OutFile "$project/Preference.yaml"
  $before = @(Get-CrystalInputInventory $project)
  & "$PSHOME/pwsh" -NoProfile -NonInteractive -Command {
    param($Runner, $Project)
    $ErrorActionPreference = 'Stop'
    foreach ($key in 'DUMPLINGS_SECRET', 'GH_DUMPLINGS_TOKEN', 'GH_TOKEN', 'GITHUB_TOKEN', 'TG_BOT_TOKEN', 'MT_BOT_TOKEN', 'GITHUB_WORKSPACE', 'NO_PROXY') { Remove-Item -LiteralPath "Env:$key" -ErrorAction Ignore }
    $env:HTTP_PROXY = $env:HTTPS_PROXY = $env:ALL_PROXY = 'http://127.0.0.1:1'
    foreach ($dependency in 'PowerHTML', 'powershell-yaml') { if (!(Get-Module -Name $dependency -ListAvailable)) { throw "Offline replay needs $dependency." } }
    Set-Location -LiteralPath $Project
    $env:DUMPLINGS_ICE_FEED_ROOT = $PWD.Path
    & $Runner -PresetPath "$Project/Runner.yaml" -ThrottleLimit 1 -EnableSubmit -Dry *>&1 | Out-File -LiteralPath "$Project/runner.log" -Width 240
  } -args "$repo/Core/Index.ps1", $project
  if ($LASTEXITCODE) { throw "$phase Core failed. See $project/runner.log" }
  if (Compare-Object -ReferenceObject $before -DifferenceObject @(Get-CrystalInputInventory $project) -CaseSensitive) { throw "$phase changed task state or reference manifests." }

  $errors = [Collections.Generic.List[string]]::new()
  $historyRequests = [Collections.Generic.List[string]]::new()
  foreach ($name in $tasks.Keys) {
    try {
      $p = $tasks[$name]
      $want = $expected[$name]
      $actual = Get-Content -LiteralPath "$project/$name.json" -Raw | ConvertFrom-Json -AsHashtable
      $rss = @($actual.Requests | Where-Object { $_ -like 'https://sourceforge.net/*' })
      foreach ($r in $actual.Requests | Where-Object { $_ -like 'https://crystalmark.info/*' }) { $historyRequests.Add($r) }
      if ($actual.Outcome -cne 'Succeeded' -or $actual.Denied.Count -or $rss.Count -ne 1 -or $rss[0] -cne "https://sourceforge.net/projects/$($p.Slug)/rss?path=") { throw 'Unexpected task outcome or requests.' }
      $registered = @($actual.Ice | Where-Object { $_ })
      if ($phase -ceq 'UnverifiedAsset') {
        if ($registered.Count) { throw 'A noncanonical installer registered notes.' }
      } else {
        if ((($registered | ForEach-Object { $_.Target.PackageLocale }) -join '|') -cne 'en-US|ja-JP') { throw 'Expected both locale registrations in policy order.' }
        $missing = $phase -cne 'Backfill' ? 'ReleaseNotes' : ''
        foreach ($r in $registered) {
          if ($r.Target.PackageIdentifier -cne $name -or $r.Target.SourceVersion -cne $want.Version -or $r.Target.PackageVersion -cne $want.Version -or
            $r.RetryRuns -ne 3 -or ($r.Fields -join '|') -cne 'ReleaseNotes' -or ($r.MissingFields -join '|') -cne $missing) { throw 'Wrong metadata fields or edition target.' }
        }
      }
      if ($phase -ceq 'Backfill') {
        if (($actual.Deliveries.Target.PackageLocale -join '|') -cne 'en-US|ja-JP') { throw 'Expected actual Dry deliveries for both locales.' }
        $pending = $families[$p.Product].Versions[1]
        foreach ($delivery in $actual.Deliveries) {
          if ($delivery.Outcome -cne 'DryRun' -or $delivery.Target.PackageIdentifier -cne $name -or $delivery.Target.PackageVersion -cne $pending -or
            $delivery.Target.SourceVersion -cne $pending -or $delivery.Values.Count -ne 1) { throw 'Deferred value targets the wrong package or release.' }
          Assert-CrystalNote -Text $delivery.Values.ReleaseNotes -Language $delivery.Target.PackageLocale.Substring(0, 2) -Label 'pending' -Edition $p.Edition
        }
      } elseif ($actual.Deliveries.Count) { throw 'Unexpected deferred delivery.' }
      $label = if ($phase -ceq 'Backfill') { 'new' }
      Assert-CrystalManifestSet -Project $project -Name $name -Version $want.Version -Asset $want.Asset -Date $want.Date -Label $label -Edition $p.Edition
      if ($phase -ceq 'Initial') { $snapshots[$name] = [ordered]@{ StateFormat = 2; State = $actual.State; IceSnapshot = $actual.Ice } }
      Write-Output "Passed $phase / $name ($($want.Version), four dry manifests)."
    } catch { $errors.Add("${phase} / ${name}: $($_.Exception.Message) [$project]") }
  }
  $declaredHistories = @($http.Keys | Where-Object { $_ -like 'https://crystalmark.info/*' })
  if ((($historyRequests | Sort-Object) -join '|') -cne (($declaredHistories | Sort-Object) -join '|')) { $errors.Add("$phase did not fetch each needed history exactly once per worker.") }
  if ($errors.Count) { throw ($errors -join [Environment]::NewLine) }
}
