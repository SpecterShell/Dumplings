#Requires -Version 7.4
# SPDX-License-Identifier: MIT
param([string]$WingetRepo, [switch]$DeclaredSource, [switch]$LeadingNotesComment, [switch]$LiteralTagPrefix)

$ErrorActionPreference = 'Stop'
$root = (Get-Item -LiteralPath "$PSScriptRoot/../..").FullName
if (!$WingetRepo) { $WingetRepo = "$root/../winget-pkgs" }
$manifests = (Get-Item -LiteralPath "$WingetRepo/manifests").FullName
. "$PSScriptRoot/Contract.ps1"
Import-Module powershell-yaml -RequiredVersion 0.4.12
. "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin WinGet.Manifest, WinGet.Repository

if ($LiteralTagPrefix -and $DeclaredSource) { throw 'The literal prefix census covers direct GitHub discovery only.' }
$layouts = foreach ($leading in $(if ($LiteralTagPrefix -and !$LeadingNotesComment) { $false, $true } else { $LeadingNotesComment.IsPresent })) {
  foreach ($locale in 'en-US', 'zh-CN') {
    foreach ($default in $false, $true) {
      @{ Locale = $locale; DefaultUrlLocale = $default; LeadingNotesComment = $leading; Tail = Get-GitHubIceTail $locale $default -DeclaredSource:$DeclaredSource -LeadingNotesComment:$leading }
    }
  }
}
$logs = @{}
foreach ($path in (git -C $root ls-files -- ':(glob)Tasks/*/Log_*.yaml')) {
  if ($path -cmatch '^Tasks/(?<task>[^/]+)/(?<file>Log_[0-9]{8}T[0-9]{6}Z\.yaml)$') {
    $logs[$Matches.task] = $Matches.file
  }
}
if ($LASTEXITCODE) { throw 'Could not enumerate tracked task history.' }
$refRevision = git -C $WingetRepo rev-parse HEAD
if ($LASTEXITCODE) { throw 'Could not identify the local WinGet reference revision.' }

$discovery = '(?m)^\$Object1 = Invoke-GitHubApi -Uri [''"]https://api\.github\.com/repos/(?<repo>[a-zA-Z0-9_.-]+/[a-zA-Z0-9_.-]+)/releases/latest[''"]$'
$versionLine = '\$Context\.CurrentState\.Version = \$Object1\.tag_name -replace '
$literalProjection = $versionLine + '''\^(?<tagPrefix>[a-zA-Z][a-zA-Z0-9_@/-]*)''(?:, '''')?'
$projection = if ($LiteralTagPrefix) { $literalProjection } else { $versionLine + '''\^v''' }
$header = "(?s)\Aparam\(\`$Context\)\s+[^\n]+\n\s*# Version\n$projection\n\s*# Installer\n"
$sourceVersionPattern = if ($LiteralTagPrefix) { '\A[0-9]+(?:\.[0-9]+)+(?:[-+][0-9a-z._+-]+)?\z' } else { '\A[0-9]+(?:\.[0-9]+)+\z' }
$downloadTag = if ($LiteralTagPrefix) { '[^?#]+' } else { '[^/?#]+' }
$download = '\Ahttps://github\.com/(?<repo>[^/]+/[^/]+)/releases/download/(?<tag>' + $downloadTag + ')/(?<asset>[^/?#]+)\z'
$block = '(?ms)^\$Context\.CurrentState\.Installer \+= \[ordered\]@\{\n(?<body>.*?)\n\}\n'
$property = '^  (?<key>Architecture|InstallerType|InstallerLocale|Scope|NestedInstallerType) += ''(?<value>[A-Za-z0-9-]+)''$'
$url = '^  InstallerUrl += \$Object1\.assets\.Where\(\{ (?<predicate>.+) \}, ''First''\)\[0\]\.browser_download_url(?: \| ConvertTo-UnescapedUri)?$'
$term = '(?:\$_\.name\.(?:Contains|EndsWith|StartsWith)\(''[^''\r\n]+''\)|\$_\.name -(?:c?match|c?notmatch|c?eq|c?ne|c?like|c?notlike) ''[^''\r\n]+'')'
$predicate = "\A$term(?: -(?:and|or) $term)*\z"
$selectors = 'Architecture', 'InstallerType', 'InstallerLocale', 'Scope', 'NestedInstallerType'
$referenceFields = @($selectors) + 'NestedInstallerFiles'
$paths = if ($DeclaredSource) {
  rg -l -g Config.yaml '^  Provider: github-release\s*$' "$root/Tasks" | ForEach-Object { Join-Path (Split-Path -Parent $_) 'Script.ps1' }
} elseif ($LiteralTagPrefix) {
  rg -l -g Script.ps1 ('^' + $literalProjection + '\s*$') "$root/Tasks"
} else {
  rg -l -g Script.ps1 'https://api.github.com/repos/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/releases/latest' "$root/Tasks"
}
$counts = [ordered]@{ LiteralLatest = @($paths).Count; ExactTail = 0; Config = 0; DiscoveryOrProjection = 0; History = 0; Reference = 0; Selected = 0 }
if ($DeclaredSource) {
  $counts.DeclaredProvider = $counts.LiteralLatest
  $counts.Remove('LiteralLatest')
}
if ($LiteralTagPrefix) {
  $counts.Remove('LiteralLatest')
  $counts.LiteralTagPrefix = 0
  $counts.MetadataTail = 0
}
$excluded = [Collections.Generic.List[object]]::new()

$cases = @(foreach ($path in ($paths | Sort-Object)) {
    $script = [IO.File]::ReadAllText($path).ReplaceLineEndings("`n").TrimEnd()
    $tagPrefix = if ($LiteralTagPrefix) {
      [regex]::Match($script, "(?m)^$literalProjection`$").Groups['tagPrefix'].Value
    }
    if ($LiteralTagPrefix -and (!$tagPrefix -or $tagPrefix -ieq 'v')) { continue }
    $task = Split-Path -Leaf (Split-Path -Parent $path)
    if ($LiteralTagPrefix) { $counts.LiteralTagPrefix++ }
    $shape = $layouts.Where({ $script.EndsWith($_.Tail, [StringComparison]::Ordinal) }, 'First')
    if (!$shape) {
      if ($LiteralTagPrefix) {
        $counts.MetadataTail++
        $excluded.Add([ordered]@{ Task = $task; Reason = 'MetadataTail' })
      }
      continue
    }
    $counts.ExactTail++
    $shape = $shape[0]
    $dir = Split-Path -Parent $path
    $reject = $null
    $detail = $null
    $config = [IO.File]::ReadAllText((Join-Path $dir 'Config.yaml')).ReplaceLineEndings("`n").TrimEnd()
    $prefix = $script.Substring(0, $script.Length - $shape.Tail.Length)
    $repo = if ($DeclaredSource) {
      [regex]::Match($config, '(?m)^    Repository: ([a-zA-Z0-9_.-]+/[a-zA-Z0-9_.-]+)$').Groups[1].Value
    } else { [regex]::Match($prefix, $discovery).Groups['repo'].Value }
    if ($config -cne (Get-GitHubIceLegacyConfig $task $repo -DeclaredSource:$DeclaredSource).TrimEnd() -or
      (Test-Path -LiteralPath (Join-Path $dir 'Ice.ps1')) -or (Test-Path -LiteralPath (Join-Path $dir 'Data.yaml'))) {
      $reject = 'Config'
    }
    $headerMatch = [regex]::Match($prefix, $header)
    $body = $prefix.Substring($headerMatch.Length)
    $blocks = [regex]::Matches($body, $block)
    if (!$reject -and (!$repo -or ($DeclaredSource -and $prefix -cnotmatch '(?m)^\$Object1 = Invoke-DumplingsTaskSource$') -or
        !$headerMatch.Success -or !$blocks.Count -or ![string]::IsNullOrWhiteSpace([regex]::Replace($body, $block, '')))) {
      $reject = 'DiscoveryOrProjection'
      $detail = if (!$repo) { 'Not a direct same-repository latest release query.' } else { 'Discovery or installer blocks differ from the exact replay shape.' }
    }
    $filters = [Collections.Generic.List[object]]::new()
    if (!$reject) {
      foreach ($match in $blocks) {
        $filter = @{}
        foreach ($line in $match.Groups['body'].Value.Split("`n")) {
          if ($line -cmatch $property -and !$filter.ContainsKey($Matches.key)) { $filter[$Matches.key] = $Matches.value }
          elseif ($line -cmatch $url -and !$filter.ContainsKey('Predicate') -and [regex]::IsMatch($Matches.predicate, $predicate)) { $filter.Predicate = $Matches.predicate }
          else { $reject = 'DiscoveryOrProjection'; $detail = 'Installer projection or selector is not supported.'; break }
        }
        if (!$filter.Predicate) { $reject = 'DiscoveryOrProjection' }
        $filters.Add($filter)
      }
    }
    if (!$reject) {
      $historyPath = $logs[$task]
      try {
        if (!$historyPath) { throw 'No tracked release log.' }
        $history = Get-Content -LiteralPath (Join-Path $dir $historyPath) -Raw | ConvertFrom-Yaml -Ordered
        if ($history.Version -isnot [string] -or $history.Version -notmatch $sourceVersionPattern -or
          $history.RealVersion -or @($history.Installer).Count -ne $filters.Count) { throw 'History does not match the plain release shape.' }
        $tag = $null
        $assets = @(foreach ($entry in $history.Installer) {
            if ($entry.InstallerUrl -notmatch $download -or
              $Matches.repo -ine $repo) { throw 'Installer is not pinned to the task repository and tag.' }
            $asset = [Uri]::UnescapeDataString($Matches.asset)
            $assetTag = if ($LiteralTagPrefix) { [Uri]::UnescapeDataString($Matches.tag) } else { $Matches.tag }
            $tag ??= $assetTag
            if ($tag -cne $assetTag -or (Get-GitHubIceSourceVersion $tag $tagPrefix) -cne $history.Version) { throw 'History does not map to one exact release.' }
            [pscustomobject]@{ name = $asset; browser_download_url = $entry.InstallerUrl }
          })
        for ($i = 0; $i -lt $filters.Count; $i++) {
          $filter = $filters[$i]
          $entry = $history.Installer[$i]
          $selected = $assets.Where([scriptblock]::Create($filter.Predicate), 'First')
          if ($selected.Count -ne 1 -or $selected[0].browser_download_url -cne $entry.InstallerUrl) { throw 'Frozen assets do not reproduce the selected URL.' }
          foreach ($key in $selectors) {
            if ($entry[$key] -cne $filter[$key]) { throw 'Frozen installer selectors differ from the current task.' }
          }
        }
      } catch { $reject = 'History'; $detail = $_.Exception.Message }
    }
    if (!$reject) {
      try {
        $version = Get-WinGetLocalPackageVersion -PackageIdentifier $task -RootPath $manifests | Select-Object -Last 1
        $model = Read-WinGetLocalManifests -PackageIdentifier $task -PackageVersion $version -RootPath $manifests | ConvertFrom-WinGetManifestYaml
        $defaultLocale = $model.DefaultLocalization.PackageLocale
        if ($shape.Locale -cne $defaultLocale -and $shape.Locale -cnotin $model.Localizations.PackageLocale) { throw 'Ice locale is not present in the WinGet reference.' }
        $references = @(foreach ($entry in $model.Installers) {
            $matches = @($filters.Where({
                  $candidate = $_
                  !@($selectors.Where({ $candidate.ContainsKey($_) -and $entry[$_] -cne $candidate[$_] })).Count
                }))
            if (!$matches.Count) { throw 'Published installer would be unmatched.' }
            $ref = [ordered]@{}
            foreach ($key in $referenceFields) {
              if ($null -ne $entry[$key]) { $ref[$key] = $entry[$key] }
            }
            $ref
          })
        if (!$references.Count) { throw 'No published installer reference.' }
      } catch { $reject = 'Reference'; $detail = $_.Exception.Message }
    }
    if ($reject) {
      $counts[$reject]++
      $exclusion = [ordered]@{ Task = $task; Reason = $reject }
      if ($LiteralTagPrefix -and $detail) { $exclusion.Detail = $detail }
      $excluded.Add($exclusion)
      continue
    }
    $counts.Selected++
    $case = [ordered]@{
      Task = $task; Repository = $repo; Locale = $shape.Locale; DefaultUrlLocale = $shape.DefaultUrlLocale
      DeclaredSource      = $DeclaredSource.IsPresent
      LeadingNotesComment = $shape.LeadingNotesComment
      BeforeSha256        = Get-GitHubIceTextHash $script
      Evidence = $historyPath; Tag = $tag
      Installers          = @(foreach ($entry in $history.Installer) {
          $expected = [ordered]@{ InstallerUrl = $entry.InstallerUrl }
          foreach ($key in $selectors) { if ($entry[$key]) { $expected[$key] = $entry[$key] } }
          $expected
        })
      ReferenceLocale = $defaultLocale; ReferenceInstallers = $references
    }
    if ($LiteralTagPrefix) { $case.TagPrefix = $tagPrefix }
    $case
  })
[ordered]@{ ReferenceRevision = $refRevision; Counts = $counts; Excluded = $excluded.ToArray(); Cases = $cases }
