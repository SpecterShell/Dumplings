#Requires -Version 7.4
# SPDX-License-Identifier: MIT
param(
  [Parameter(Mandatory)][string]$SourceDirectory,
  [string]$WingetRepo,
  [switch]$Refresh
)

$ErrorActionPreference = 'Stop'
$root = (Get-Item "$PSScriptRoot/../..").FullName
if (!$WingetRepo) { $WingetRepo = "$root/../winget-pkgs" }
$manifests = (Get-Item "$WingetRepo/manifests").FullName
$revision = git -C $WingetRepo rev-parse HEAD
if ($LASTEXITCODE) { throw 'Cannot identify the WinGet reference revision.' }
. "$PSScriptRoot/Contract.ps1"
Import-Module powershell-yaml -RequiredVersion 0.4.12
. "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin WinGet.Manifest, WinGet.Repository

$cases = [ordered]@{
  'ccch1mneyyy.dsh-TUI'       = @{ Locale = 'zh-CN'; SplitUrl = $true; SortStable = $true }
  'Okazaki-Yumemi.YMarkdownG' = @{ Locale = 'zh-CN'; SortStable = $true }
  'chezhe.Aleph'              = @{ Locale = 'en-US'; DefaultUrl = $true }
  'EYHN.SpaceThumbnails'      = @{ Locale = 'en-US'; DefaultUrl = $true }
  'IsHexx.ToDoReminder'       = @{ Locale = 'zh-CN' }
  'tp7.Sushi'                 = @{ Locale = 'en-US'; DefaultUrl = $true }
  'yinxulai.OSW'              = @{ Locale = 'en-US'; Custom = $true }
}
if ($Refresh) { $null = New-Item -Path $SourceDirectory -ItemType Directory -Force }
foreach ($task in $cases.Keys) {
  $case = $cases[$task]
  $source = [IO.File]::ReadAllText("$root/Tasks/$task/Script.ps1").ReplaceLineEndings("`n").TrimEnd()
  $discovery = [regex]::Match($source, 'https://api\.github\.com/(?<endpoint>repos/(?<repo>[a-zA-Z0-9_.-]+/[a-zA-Z0-9_.-]+)/releases(?:/latest)?)')
  if (!$discovery.Success -or [bool]$case.Custom -ne $discovery.Value.EndsWith('/latest', [StringComparison]::Ordinal)) {
    throw "$task has an unverified discovery endpoint."
  }
  $repo = $discovery.Groups['repo'].Value
  if ($case.Custom) {
    $tailStart = $source.IndexOf('$TaskUpdate = Get-DumplingsTaskUpdate', [StringComparison]::Ordinal)
    if ($tailStart -lt 0) { throw "$task has no legacy update block." }
    $case.LegacyTail = $source.Substring($tailStart)
    if ($case.LegacyTail.Contains('Register-DumplingsTaskIce')) {
      $previous = Get-Content -LiteralPath "$PSScriptRoot/Fixtures.jsonl" | ConvertFrom-Json -AsHashtable |
        Where-Object Task -CEQ $task
      $case.LegacyTail = $previous.LegacyTail
    }
  }
  $legacy = Get-ReleaseListIceTail $case
  $migrated = Get-ReleaseListIceTail $case -Migrated
  if ($source.EndsWith($migrated, [StringComparison]::Ordinal)) {
    $source = $source.Substring(0, $source.Length - $migrated.Length) + $legacy
  } elseif (!$source.EndsWith($legacy, [StringComparison]::Ordinal)) {
    throw "$task has no matching legacy tail."
  }
  $path = Join-Path $SourceDirectory "$task.json"
  if ($Refresh) {
    $raw = gh api --method GET $discovery.Groups['endpoint'].Value
    if ($LASTEXITCODE -ne 0) { throw "$task GitHub collection failed." }
    [IO.File]::WriteAllText($path, $raw)
  }
  $entries = @(Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -AsHashtable)
  $release = if ($case.SortStable) {
    $entries.Where({ !$_.draft -and !$_.prerelease -and $_.tag_name -match '^v\d+\.\d+\.\d+$' }) |
      Sort-Object -Property { [ChunkVersion]($_.tag_name -replace '^v') } -Bottom 1
  } else { $entries[0] }
  if (!$release -or $release.id -le 0 -or $release.draft -or [string]::IsNullOrWhiteSpace($release.body) -or
    $release.url -ine "https://api.github.com/repos/$repo/releases/$($release.id)") {
    throw "$task has no verified release with notes."
  }
  $logPath = git -C $root ls-files -- "Tasks/$task/Log_*.yaml" | Sort-Object | Select-Object -Last 1
  if (!$logPath) { throw "$task has no tracked release log." }
  $log = Get-Content -LiteralPath "$root/$logPath" -Raw | ConvertFrom-Yaml -Ordered
  $notesLocale = $case.SplitUrl ? 'en-US' : $case.Locale
  $notesUrl = @($log.Locale | Where-Object { $_.Key -ceq 'ReleaseNotesUrl' -and ($case.DefaultUrl -or $_.Locale -ceq $notesLocale) })
  $publicTagUrl = "https://github.com/$repo/releases/tag/$($release.tag_name)"
  if ($log.RealVersion -or ($release.tag_name -replace '^v') -cne $log.Version -or
    $notesUrl.Count -ne 1 -or $notesUrl[0].Value -ine $release.html_url -or $release.html_url -ine $publicTagUrl) {
    throw "$task release identity differs from the recorded version or notes URL."
  }
  $installers = @(ConvertTo-AlternateGitHubIceInstallerFixture $log.Installer)
  if (!$installers.Count) { throw "$task has no recorded installers." }
  foreach ($installer in $installers) {
    if (@($release.assets | Where-Object browser_download_url -CEQ $installer.InstallerUrl).Count -ne 1) {
      throw "$task has an unverified installer URL."
    }
  }
  $model = Read-WinGetLocalManifests -PackageIdentifier $task -PackageVersion $log.Version -RootPath $manifests | ConvertFrom-WinGetManifestYaml
  $defaultLocale = $model.DefaultLocalization.PackageLocale
  $locales = @($defaultLocale) + @($model.Localizations.PackageLocale)
  if ($model.PackageIdentifier -cne $task -or $model.PackageVersion -cne $log.Version -or
    $case.Locale -cnotin $locales -or (!$case.DefaultUrl -and $notesLocale -cnotin $locales)) {
    throw "$task does not match the exact WinGet identity and locales."
  }
  $projection = @(foreach ($entry in $entries) {
      $row = [ordered]@{ id = $entry.id; tag_name = $entry.tag_name; draft = $entry.draft; prerelease = $entry.prerelease }
      if ($entry.id -eq $release.id) {
        $row.url = $entry.url
        $row.html_url = $entry.html_url
        $row.published_at = ([datetimeoffset]$entry.published_at).ToUniversalTime().ToString('o')
        $row.assets = @($entry.assets | Select-Object name, browser_download_url)
      }
      $row
    })
  [ordered]@{
    Task = $task; Log = $logPath; Repository = $repo; Version = $log.Version; Locale = $case.Locale
    DefaultUrl = [bool]$case.DefaultUrl; SplitUrl = [bool]$case.SplitUrl; Custom = [bool]$case.Custom; SortStable = [bool]$case.SortStable
    LegacyTail = $case.LegacyTail; BeforeSha256 = Get-GitHubIceTextHash $source
    BodySha256 = Get-GitHubIceTextHash $release.body; ReleaseId = [string]$release.id; Discovery = $discovery.Value
    Releases = $projection; Installers = $installers
    ReferenceRevision = $revision; ReferenceLocale = $defaultLocale; ReferenceLocales = $locales
    ReferenceInstallers = @(ConvertTo-AlternateGitHubIceInstallerFixture $model.Installers -Reference)
  } | ConvertTo-Json -Depth 12 -Compress
}
