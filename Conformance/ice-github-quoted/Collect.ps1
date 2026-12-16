#Requires -Version 7.6
# SPDX-License-Identifier: MIT
param([Parameter(Mandatory)][string]$SourceDirectory, [string]$WingetRepo, [switch]$FetchMissing, [string[]]$Task)

$ErrorActionPreference = 'Stop'
$root = (Get-Item "$PSScriptRoot/../..").FullName
if (!$WingetRepo) { $WingetRepo = "$root/../winget-pkgs" }
$manifests = (Get-Item "$WingetRepo/manifests").FullName
$revision = git -C $WingetRepo rev-parse HEAD
if ($LASTEXITCODE) { throw 'Cannot identify the WinGet reference revision.' }
. "$PSScriptRoot/Contract.ps1"
Import-Module powershell-yaml -RequiredVersion 0.4.12
. "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin WinGet.Manifest, WinGet.Repository

$layouts = @(foreach ($locale in 'en-US', 'zh-CN') {
    foreach ($default in $true, $false) {
      $layout = @{ Locale = $locale; DefaultUrl = $default }
      $layout.BeforeTail = Get-ReleaseListIceTail $layout
      $layout.AfterTail = Get-ReleaseListIceTail $layout -Migrated
      $layout
    }
  })
$endpoint = '(?m)^\$Object1 = Invoke-GitHubApi -Uri "https://api\.github\.com/repos/(?<repo>[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)/releases/latest"$'
$header = '(?s)\Aparam\(\$Context\)\s+' + $endpoint + '\s+\$Context\.CurrentState\.Version = \$Object1\.tag_name -replace ''\^v''\s+'
$blocks = '(?ms)^\$Context\.CurrentState\.Installer \+= \[ordered\]@\{\n(?<body>[^{}]*(?:\{[^{}]*\}[^{}]*)?)\n\}\n'
$property = '^  (?<key>Architecture|InstallerType|InstallerLocale|Scope|NestedInstallerType) += ''(?<value>[A-Za-z0-9-]+)''$'
$url = '^  InstallerUrl += \$Object1\.assets\.Where\(\{ (?<predicate>.+) \}, ''First''\)\[0\]\.browser_download_url(?: \| ConvertTo-UnescapedUri)?$'
$literal = '(?:''[^''\r\n]+''|\x22[^\x22$`\r\n]+\x22)'
$term = '(?:-not )?\$_\.name\.(?:Contains|EndsWith|StartsWith)\(' + $literal + '\)|\$_\.name -(?:c?match|c?notmatch|c?eq|c?ne|c?like|c?notlike) ' + $literal
$predicate = "\A(?:$term)(?: -(?:and|or) (?:$term))*\z"
$paths = @(rg -l -g Script.ps1 'https://api.github.com/repos/[^/]+/[^/]+/releases/latest"' "$root/Tasks" | Sort-Object)
$logs = @{}
foreach ($path in (git -C $root ls-files -- ':(glob)Tasks/*/Log_*.yaml')) {
  if ($path -cmatch '^Tasks/(?<task>[^/]+)/Log_[0-9]{8}T[0-9]{6}Z\.yaml$') { $logs[$Matches.task] = $path }
}
if ($LASTEXITCODE) { throw 'Cannot enumerate tracked release logs.' }
if ($FetchMissing) { $null = New-Item -Path $SourceDirectory -ItemType Directory -Force }

$cases = [Collections.Generic.List[object]]::new()
$excluded = [Collections.Generic.List[object]]::new()
$counts = [ordered]@{ QuotedPaths = $paths.Count; MatchingTail = 0; QualifyingShape = 0; Qualified = 0 }
foreach ($path in $paths) {
  $dir = Split-Path -Parent $path
  $name = Split-Path -Leaf $dir
  if ($Task -and $name -cnotin $Task) { continue }
  $source = [IO.File]::ReadAllText($path).ReplaceLineEndings("`n").TrimEnd()
  $discovery = [regex]::Match($source, $endpoint)
  if (!$discovery.Success) { continue }
  $repo = $discovery.Groups['repo'].Value
  $config = [IO.File]::ReadAllText("$dir/Config.yaml").ReplaceLineEndings("`n")
  $legacy = Get-GitHubIceLegacyConfig $name $repo
  $shape = $layouts.Where({
      $source.EndsWith($_.BeforeTail, [StringComparison]::Ordinal) -or
      ($Task -and $source.EndsWith($_.AfterTail, [StringComparison]::Ordinal) -and
      (Test-QuotedGitHubIceConfigEqual $config (Get-GitHubIceConfig $legacy $repo $_.Locale)))
    }, 'First')
  if (!$shape) { continue }
  $counts.MatchingTail++
  $shape = $shape[0]
  $item = [ordered]@{ Task = $name; Repository = $repo; Locale = $shape.Locale; DefaultUrl = $shape.DefaultUrl }
  $stage = 'Shape'
  try {
    if ((Test-Path "$dir/Ice.ps1") -or (!$Task -and (Test-Path "$dir/Data.yaml"))) { throw 'Existing task-local Ice handler or task data.' }
    $plan = Get-QuotedGitHubIcePlan -Fixture $item -Source $source -Config $config -Before:($config -ceq $legacy)
    $item.BeforeSha256 = Get-GitHubIceTextHash $plan.Before
    $prefix = $plan.Before.Substring(0, $plan.Before.Length - $shape.BeforeTail.Length) -creplace '(?m)^[ \t]*#[^\n]*\n', ''
    $start = [regex]::Match($prefix, $header)
    if (!$start.Success) { throw 'Version is not tag minus v, or discovery has extra logic.' }
    $scriptBody = $prefix.Substring($start.Length)
    $items = [regex]::Matches($scriptBody, $blocks)
    if (!$items.Count -or ![string]::IsNullOrWhiteSpace([regex]::Replace($scriptBody, $blocks, ''))) { throw 'Installer blocks are not isolated literal projections.' }
    $selectors = @(foreach ($block in $items) {
        $filter = [ordered]@{}
        foreach ($line in $block.Groups['body'].Value.Split("`n")) {
          if ($line -cmatch $property -and !$filter.Contains($Matches.key)) { $filter[$Matches.key] = $Matches.value }
          elseif ($line -cmatch $url -and !$filter.Contains('Predicate') -and [regex]::IsMatch($Matches.predicate, $predicate)) { $filter.Predicate = $Matches.predicate }
          else { throw 'Installer contains a dynamic expression or unsupported field.' }
        }
        if (!$filter.Predicate) { throw 'Installer selector is missing.' }
        $filter
      })
    $counts.QualifyingShape++
    $stage = 'History'
    $logPath = $logs[$name]
    if (!$logPath) { throw 'No tracked release log.' }
    $log = Get-Content -LiteralPath "$root/$logPath" -Raw | ConvertFrom-Yaml -Ordered
    $tagBase = "https://github.com/$repo/releases/tag/"
    $notesLink = @($log.Locale | Where-Object { $_.Key -ceq 'ReleaseNotesUrl' -and ($shape.DefaultUrl -or $_.Locale -ceq $shape.Locale) })
    if ($log.RealVersion -or $notesLink.Count -ne 1 -or !$notesLink[0].Value.StartsWith($tagBase, [StringComparison]::OrdinalIgnoreCase)) {
      throw 'History does not identify one exact same-repository tag.'
    }
    $tag = [uri]::UnescapeDataString($notesLink[0].Value.Substring($tagBase.Length))
    if ($tag -notmatch '\Av?[0-9]+(?:\.[0-9]+)+\z' -or ($tag -replace '^v') -cne $log.Version) {
      throw 'The recorded tag does not project to the recorded version.'
    }
    if ($selectors.Count -ne @($log.Installer).Count) { throw 'The current installer count differs from the recorded release.' }
    $installers = @(ConvertTo-AlternateGitHubIceInstallerFixture $log.Installer)
    $stage = 'Reference'
    try { $versions = @(Get-WinGetLocalPackageVersion -PackageIdentifier $name -RootPath $manifests) }
    catch { throw 'No published versions available in the local WinGet checkout.' }
    if (!$versions.Count) { throw 'No published versions available in the local WinGet checkout.' }
    $reference = $log.Version -cin $versions ? $log.Version : $versions[-1]
    $model = Read-WinGetLocalManifests -PackageIdentifier $name -PackageVersion $reference -RootPath $manifests | ConvertFrom-WinGetManifestYaml
    $default = $model.DefaultLocalization.PackageLocale
    $locales = @($default) + @($model.Localizations.PackageLocale)
    if ($model.PackageIdentifier -cne $name -or $model.PackageVersion -cne $reference -or $shape.Locale -cnotin $locales) {
      throw 'The WinGet reference does not match the package or notes locale.'
    }
    $referenceInstallers = @(ConvertTo-AlternateGitHubIceInstallerFixture $model.Installers -Reference)
    if (!$referenceInstallers.Count) { throw 'No published installer references.' }
    foreach ($published in $referenceInstallers) {
      $matchingInstallers = @($installers.Where({
            $expected = $_
            !@($expected.Keys.Where({ $_ -cne 'InstallerUrl' -and $published[$_] -cne $expected[$_] })).Count
          }, 'First'))
      if (!$matchingInstallers.Count) { throw 'The task does not match all published installer selectors.' }
    }
    $stage = 'Source'
    $capture = Join-Path $SourceDirectory "$name.json"
    if (!(Test-Path -LiteralPath $capture)) {
      if (!$FetchMissing) { throw 'No captured exact-tag response.' }
      $raw = gh api --method GET "repos/$repo/releases/tags/$([uri]::EscapeDataString($tag))"
      if ($LASTEXITCODE -ne 0) { throw 'Exact-tag GET failed.' }
      [IO.File]::WriteAllText($capture, $raw)
    }
    $release = Get-Content -LiteralPath $capture -Raw | ConvertFrom-Json -AsHashtable
    if ($release.tag_name -cne $tag -or $release.id -le 0 -or $release.draft -or
      $release.url -ine "https://api.github.com/repos/$repo/releases/$($release.id)" -or $release.html_url -ine $notesLink[0].Value) {
      throw 'GitHub release identity differs from the tracked release.'
    }
    if ([string]::IsNullOrWhiteSpace($release.body)) { throw 'The exact release has no publisher body to compare.' }
    $stage = 'Assets'
    for ($i = 0; $i -lt $selectors.Count; $i++) {
      $filter = $selectors[$i]
      $assets = @($release.assets.Where([scriptblock]::Create($filter.Predicate), 'First'))
      if ($assets.Count -ne 1 -or $assets[0].browser_download_url -cne $installers[$i].InstallerUrl) { throw 'Full ordered asset list does not reproduce the logged installer.' }
      foreach ($key in @('Architecture', 'InstallerType', 'InstallerLocale', 'Scope', 'NestedInstallerType')) {
        if ($filter[$key] -cne $installers[$i][$key]) { throw "Installer selector $key differs from the tracked projection." }
      }
    }
    $item.Log = $logPath
    $item.Version = $log.Version
    $item.BodySha256 = Get-GitHubIceTextHash $release.body
    $item.ReferenceVersion = $reference
    $item.ReferenceLocale = $default
    $item.ReferenceInstallers = $referenceInstallers
    $item.Installers = $installers
    $item.Release = [ordered]@{
      id = $release.id; tag_name = $release.tag_name; url = $release.url; html_url = $release.html_url; draft = $false
      published_at = ([datetimeoffset]$release.published_at).ToUniversalTime().ToString('o')
      assets       = @($release.assets | Select-Object name, browser_download_url)
    }
    $cases.Add($item)
    $counts.Qualified++
  } catch { $excluded.Add([ordered]@{ Task = $name; Stage = $stage; Reason = $_.Exception.Message }) }
}
if ($Task) {
  $collectedNames = @($cases | ForEach-Object { $_.Task })
  $missingTasks = @($Task | Where-Object { $_ -cnotin $collectedNames })
  if ($missingTasks.Count -gt 0) {
    throw "Requested quoted GitHub Ice task(s) produced no fixture case: $($missingTasks -join ', ')"
  }
}
[ordered]@{ ReferenceRevision = $revision; Counts = $counts; Excluded = $excluded.ToArray(); Cases = $cases.ToArray() }
