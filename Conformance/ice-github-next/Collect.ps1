#Requires -Version 7.4
# SPDX-License-Identifier: MIT
param([Parameter(Mandatory)][string]$BodyCapture, [string]$WingetRepo)

$ErrorActionPreference = 'Stop'
$root = (Get-Item "$PSScriptRoot/../..").FullName
if (!$WingetRepo) { $WingetRepo = "$root/../winget-pkgs" }
$manifests = (Get-Item "$WingetRepo/manifests").FullName
$revision = git -C $WingetRepo rev-parse HEAD
if ($LASTEXITCODE) { throw 'Cannot identify the WinGet reference revision.' }
. "$PSScriptRoot/Contract.ps1"
Import-Module powershell-yaml -RequiredVersion 0.4.12
. "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin WinGet.Manifest, WinGet.Repository

$urlLocales = [ordered]@{
  'Cindy.Cindy'             = 'zh-CN'
  'Cindy.Cindy.CN'          = 'zh-CN'
  'czm15053.TrellisCard'    = 'zh-CN'
  'SuperGness.Codey'        = 'zh-CN'
  'DataElement.DSHDesktop'  = 'en-US'
  'mantougg.awem'           = 'en-US'
  'qingchencloud.cftunnel'  = 'en-US'
  'xiazhi88.Desic-Terminal' = 'en-US'
}
$bodies = [ordered]@{}
$releases = @{}
$cases = @(foreach ($task in $urlLocales.Keys) {
    $dir = "$root/Tasks/$task"
    $source = [IO.File]::ReadAllText("$dir/Script.ps1").ReplaceLineEndings("`n").TrimEnd()
    if ($source -cnotmatch '(?m)^\$Object1 = Invoke-GitHubApi -Uri ''https://api\.github\.com/repos/([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)/releases/latest''$') {
      throw "$task has no exact repository declaration."
    }
    $repo = $Matches[1]
    $urlLocale = $urlLocales[$task]
    $legacyTail = Get-AlternateGitHubIceTail $urlLocale
    $migratedTail = Get-AlternateGitHubIceTail $urlLocale -Migrated
    if ($source.EndsWith($migratedTail, [StringComparison]::Ordinal)) {
      $source = $source.Substring(0, $source.Length - $migratedTail.Length) + $legacyTail
    } elseif (!$source.EndsWith($legacyTail, [StringComparison]::Ordinal)) {
      throw "$task does not have the expected notes block."
    }
    $logPath = git -C $root ls-files -- "Tasks/$task/Log_*.yaml" | Sort-Object | Select-Object -Last 1
    if (!$logPath) { throw "$task has no tracked release log." }
    $log = Get-Content -LiteralPath "$root/$logPath" -Raw | ConvertFrom-Yaml -Ordered
    $notesUrl = @($log.Locale | Where-Object { $_.Key -ceq 'ReleaseNotesUrl' -and $_.Locale -ceq $urlLocale })
    $tagUrl = "https://github.com/$repo/releases/tag/"
    if ($notesUrl.Count -ne 1 -or !$notesUrl[0].Value.StartsWith($tagUrl, [StringComparison]::OrdinalIgnoreCase)) {
      throw "$task has no matching historical release URL."
    }
    $tag = [uri]::UnescapeDataString($notesUrl[0].Value.Substring($tagUrl.Length))
    if ($log.RealVersion -or ($tag -replace '^v') -cne $log.Version) { throw "$task has a version mismatch." }
    $uri = "https://api.github.com/repos/$repo/releases/tags/$([uri]::EscapeDataString($tag))"
    if (!$releases.ContainsKey($uri)) { $releases[$uri] = Invoke-RestMethod -Uri $uri -TimeoutSec 20 }
    $release = $releases[$uri]
    if ($release.tag_name -cne $tag -or $release.id -le 0 -or $release.draft -or
      $release.url -ine "https://api.github.com/repos/$repo/releases/$($release.id)" -or
      $release.html_url -ine $notesUrl[0].Value) { throw "$task has an unverified release identity." }
    $installers = @(ConvertTo-AlternateGitHubIceInstallerFixture $log.Installer)
    if (!$installers.Count) { throw "$task has no recorded installers." }
    foreach ($installer in $installers) {
      if (@($release.assets | Where-Object browser_download_url -CEQ $installer.InstallerUrl).Count -ne 1) {
        throw "$task has an unverified installer URL."
      }
    }
    $versions = @(Get-WinGetLocalPackageVersion -PackageIdentifier $task -RootPath $manifests)
    $reference = $log.Version -cin $versions ? $log.Version : $versions[-1]
    $model = Read-WinGetLocalManifests -PackageIdentifier $task -PackageVersion $reference -RootPath $manifests | ConvertFrom-WinGetManifestYaml
    $defaultLocale = $model.DefaultLocalization.PackageLocale
    $locales = @($defaultLocale) + @($model.Localizations.PackageLocale)
    if ($model.PackageIdentifier -cne $task -or $model.PackageVersion -cne $reference -or
      'zh-CN' -cnotin $locales -or $urlLocale -cnotin $locales) { throw "$task has an unverified WinGet identity or locale." }
    $bodies[[string]$release.id] = $release.body
    [ordered]@{
      Task = $task; Log = $logPath; Repository = $repo; Version = $log.Version; UrlLocale = $urlLocale
      BeforeSha256        = Get-GitHubIceTextHash $source
      BodySha256          = Get-GitHubIceTextHash $release.body
      Release             = [ordered]@{
        id = $release.id; tag_name = $tag; url = $release.url; html_url = $release.html_url; draft = $false
        published_at = ([datetimeoffset]$release.published_at).ToUniversalTime().ToString('o')
        assets       = @($release.assets | Select-Object name, browser_download_url)
      }
      Installers          = $installers
      ReferenceRevision = $revision; ReferenceVersion = $reference; ReferenceLocale = $defaultLocale; ReferenceLocales = @($locales)
      ReferenceInstallers = @(ConvertTo-AlternateGitHubIceInstallerFixture $model.Installers -Reference)
    }
  })
[IO.File]::WriteAllText($BodyCapture, ($bodies | ConvertTo-Json -Depth 5 -Compress))
$cases | ForEach-Object { ConvertTo-Json -InputObject $_ -Depth 12 -Compress }
