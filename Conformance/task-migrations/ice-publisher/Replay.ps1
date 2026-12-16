#Requires -Version 7.6
<#
.SYNOPSIS
  Replay Javelin PDF Reader discovery and deferred publisher notes through real Core, offline.
.NOTES
  Evidence in Tasks/DrumlinSecurity.JavelinPDFReader: Log_20260805T151011Z.yaml (3.1.0.46), Log_20260903T102921Z.yaml (3.1.0.47), and Log_20260907T110122Z.yaml (3.1.0.48) each have Locale: [] and no ReleaseTime. Log_20250809T081158Z.yaml (3.1.0.44) has both fields.
  On 2026-12-04, https://www.drumlinsecurity.com/releasenotes.php listed those three versions in its shared Windows h4 section, spelling 3.1.0.46 as 3.1.046 with an explicit Aug 5th 2026 date, and listing 3.1.0.47 and 3.1.0.48 together with Sept 7th but no year. https://www.drumlinsecurity.com/javelindownloads.php listed 3.1.0.48 for Windows. This establishes missing recorded metadata and later visibility, not the publisher's posting dates.
  The HTML below reproduces the relevant markup and version spellings. Notes text, the separate 3.1.0.47 heading, and the wrong-version entries are synthetic test controls.
#>
[CmdletBinding()]
param ()

$ErrorActionPreference = 'Stop'
Import-Module powershell-yaml -RequiredVersion 0.4.12
$repo = (Resolve-Path -LiteralPath "$PSScriptRoot/../../..").ProviderPath
$taskName = 'DrumlinSecurity.JavelinPDFReader'
$id = "$taskName.3"
$downloads = 'https://www.drumlinsecurity.com/javelindownloads.php'
$changelog = 'https://www.drumlinsecurity.com/releasenotes.php'
$prior = '3.1.0.44'
$pending = '3.1.0.46'
$newer = '3.1.0.47'
$oldNotes = 'Old release notes must not leak.'
$lateNotes = 'Backfilled notes for the pending build.'
$newNotes = 'Notes for the newer build only.'
$cases = [ordered]@{
  Initial          = @{
    Version = $pending; Missing = 'ReleaseNotes', 'ReleaseTime'
    Html = "<h4>Javelin3 and Javelin3Pro for Windows $prior (Aug 9th 2025)</h4><p>$oldNotes</p>"
  }
  BackfillWithNew  = @{
    Version = $newer; Notes = $newNotes; Date = '2026-09-03'; RetryDate = '2026-08-05'; RetryNotes = $lateNotes
    Html = @"
<h4>Javelin3 and Javelin3Pro for Windows $newer (Sept 3rd 2026)</h4><p>$newNotes</p>
<h4>Javelin3 and Javelin3Pro for Windows $prior (Aug 9th 2025), 3.1.046 (Aug 5th 2026)</h4><p>$lateNotes</p>
<h4>Javelin3 for macOS $pending (Nov 1st 2026)</h4><p>Do not include neighboring sections.</p>
"@
  }
  WrongVersion     = @{
    Version = $newer; Missing = 'ReleaseNotes', 'ReleaseTime'
    Html = @"
<h4>Javelin3 and Javelin3Pro for Windows 3.1.0.460 (Sept 3rd 2026), 3.1.0470 (Sept 7th 2026)</h4><p>Longer version tokens are not matches.</p>
<h4>Javelin3 for macOS $pending and $newer (Nov 1st 2026)</h4><p>Wrong platform.</p>
<h4>Javelin3Pro for Windows $pending and $newer (Nov 2nd 2026)</h4><p>Wrong edition.</p>
"@
  }
  GroupWithoutYear = @{
    Version = '3.1.0.48'; Notes = $lateNotes; Missing = 'ReleaseTime'; RetryDate = '2026-08-05'; RetryNotes = $lateNotes
    Html = "<h4>Javelin3 and Javelin3Pro for Windows 3.1.046 (Aug 5th 2026), 3.1.0.47 and 3.1.0.48 (Sept 7th)</h4><p>$lateNotes</p>"
  }
  DateWithoutNotes = @{
    Version = $newer; Date = '2026-09-03'; Missing = 'ReleaseNotes'
    Html = "<h4>Javelin3 for Windows $newer (Sept 3rd 2026)</h4><h4>Javelin3 for Windows $prior (Aug 9th 2025)</h4><p>$oldNotes</p>"
  }
}

function Get-PublisherInstallerUrl ($Version) {
  "https://www.drumlinsecurity.com/kits/windows/javelin${Version}setup.exe"
}

function Get-PublisherInstallerHash ($Url) {
  [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes("fixture:$Url")))
}

function Write-PublisherReference ($Project) {
  $path = (New-Item -ItemType Directory -Path "$Project/reference/manifests/d/DrumlinSecurity/JavelinPDFReader/3/$prior" -Force).FullName
  $url = Get-PublisherInstallerUrl $prior
  $docs = [ordered]@{
    "$id.yaml"              = @{ ManifestType = 'version'; DefaultLocale = 'en-US' }
    "$id.installer.yaml"    = @{
      ManifestType = 'installer'; InstallerType = 'inno'; Scope = 'machine'; ReleaseDate = '2025-08-09'
      Installers = @(@{ Architecture = 'x86'; InstallerUrl = $url; InstallerSha256 = Get-PublisherInstallerHash $url })
    }
    "$id.locale.en-US.yaml" = @{
      ManifestType = 'defaultLocale'; PackageLocale = 'en-US'; Publisher = 'Drumlin Security Ltd.'
      PackageName = 'Javelin3 PDF Reader'; License = 'Proprietary'; ShortDescription = 'Javelin PDF reader fixture'; ReleaseNotes = $oldNotes
    }
    "$id.locale.zh-CN.yaml" = @{ ManifestType = 'locale'; PackageLocale = 'zh-CN'; Description = 'Secondary locale remains unchanged.' }
  }
  foreach ($name in $docs.Keys) {
    $doc = $docs[$name]
    $doc.PackageIdentifier = $id
    $doc.PackageVersion = $prior
    $doc.ManifestVersion = '1.10.0'
    $doc | ConvertTo-Yaml -OutFile (Join-Path $path $name)
  }
}

function Get-PublisherInputInventory ($Project) {
  foreach ($f in Get-ChildItem -LiteralPath "$Project/Tasks", "$Project/reference" -File -Force -Recurse | Sort-Object FullName) {
    "$($f.FullName)|$($f.LastWriteTimeUtc.Ticks)|$((Get-FileHash -LiteralPath $f.FullName).Hash)"
  }
}

function Assert-PublisherManifestSet ($Project, $Fixture, $InstallerUrl) {
  $path = "$Project/Outputs/WinGet/$taskName/offline-pub"
  $docs = @{}
  foreach ($file in Get-ChildItem -LiteralPath "$Project/Outputs" -File -Filter '*.yaml' -Recurse) {
    if ($file.DirectoryName -ne [IO.Path]::GetFullPath($path)) { throw "Unexpected dry manifest path: $($file.FullName)" }
    $doc = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Yaml -Ordered
    if ($doc.PackageIdentifier -cne $id -or $doc.PackageVersion -cne $Fixture.Version) { throw "Unexpected package identity in $file" }
    $docs[$file.Name] = $doc
  }
  $installers = @($docs["$id.installer.yaml"].Installers)
  $date = $installers[0].ReleaseDate ?? $docs["$id.installer.yaml"].ReleaseDate
  if ($date -is [datetime]) { $date = $date.ToString('yyyy-MM-dd') }
  if ($docs.Count -ne 4 -or $docs["$id.yaml"].DefaultLocale -cne 'en-US' -or
    $docs["$id.locale.en-US.yaml"].ReleaseNotes -cne $Fixture.Notes -or
    $docs["$id.locale.zh-CN.yaml"].Description -cne 'Secondary locale remains unchanged.' -or $docs["$id.locale.zh-CN.yaml"].ReleaseNotes -or
    $installers.Count -ne 1 -or $installers[0].Architecture -cne 'x86' -or $installers[0].InstallerUrl -cne $InstallerUrl -or
    $installers[0].InstallerSha256 -cne (Get-PublisherInstallerHash $InstallerUrl) -or $date -cne $Fixture.Date) {
    throw "Wrong metadata or installer, or missing manifest documents at $path"
  }
}

$run = [IO.Directory]::CreateTempSubdirectory('Dumplings-Ice-Publisher-').FullName
Write-Output "Javelin Ice replay evidence: $run"
$snapshot = $null
foreach ($name in $cases.Keys) {
  $case = $cases[$name]
  $project = Join-Path $run $name
  $hooks = (New-Item -ItemType Directory -Path "$project/Modules/Replay/Hooks" -Force).FullName
  Copy-Item -LiteralPath "$PSScriptRoot/WorkerStarting.ps1", "$PSScriptRoot/TaskCompleted.ps1" -Destination $hooks
  $null = & "$PSScriptRoot/../New-ReplayRunnerPreset.ps1" -Project $project -Plugin Task.Package, Content.Html, Content.Format
  $task = (New-Item -ItemType Directory -Path "$project/Tasks/$taskName" -Force).FullName
  Copy-Item -LiteralPath "$repo/Tasks/$taskName/Config.yaml", "$repo/Tasks/$taskName/Script.ps1", "$repo/Tasks/$taskName/Ice.ps1" -Destination $task
  if ($snapshot) { $snapshot | ConvertTo-Yaml -OutFile "$task/Log_1.yaml" }
  else { @{ StateFormat = 2; State = @{ Version = $prior; Installer = @(@{ InstallerUrl = Get-PublisherInstallerUrl $prior }); Locale = @() } } | ConvertTo-Yaml -OutFile "$task/Log_1.yaml" }
  Write-PublisherReference $project
  $url = Get-PublisherInstallerUrl $case.Version
  @{ Installer = $url; Html = $case.Html } | ConvertTo-Json | Set-Content -LiteralPath "$project/responses.json"
  [ordered]@{
    EnableWrite = $true; SkipInstallerAnalysis = $true; LocalRepoPath = "$project/reference"
    WinGetOriginRepoOwner = 'offline'; WinGetOriginRepoName = 'offline-reference'; PowerShellModules = @('PowerHTML', 'powershell-yaml')
  } | ConvertTo-Yaml -OutFile "$project/Preference.yaml"

  $before = @(Get-PublisherInputInventory $project)
  & "$PSHOME/pwsh" -NoProfile -NonInteractive -Command {
    param($Runner, $Project, $TaskName)
    $ErrorActionPreference = 'Stop'
    foreach ($key in 'DUMPLINGS_SECRET', 'GH_DUMPLINGS_TOKEN', 'GITHUB_TOKEN', 'GH_TOKEN', 'TG_BOT_TOKEN', 'MT_BOT_TOKEN', 'GITHUB_WORKSPACE', 'NO_PROXY') {
      Remove-Item -LiteralPath "Env:$key" -ErrorAction Ignore
    }
    $env:HTTP_PROXY = $env:HTTPS_PROXY = $env:ALL_PROXY = 'http://127.0.0.1:1'
    foreach ($module in 'PowerHTML', 'powershell-yaml') {
      if (!(Get-Module $module -ListAvailable)) { throw "Offline replay requires installed PowerShell module $module." }
    }
    Set-Location -LiteralPath $Project
    $env:DUMPLINGS_ICE_PUBLISHER_ROOT = $PWD.Path
    & $Runner -PresetPath "$Project/Runner.yaml" -Name $TaskName -ThrottleLimit 1 -EnableSubmit -Dry *>&1 | Out-File -LiteralPath "$Project/runner.log" -Width 240
  } -args "$repo/Core/Index.ps1", $project, $taskName
  if ($LASTEXITCODE) { throw "$name failed to run Core. Evidence: $project" }
  $after = @(Get-PublisherInputInventory $project)
  if (Compare-Object -ReferenceObject $before -DifferenceObject $after -CaseSensitive) { throw "$name changed task state or reference manifests." }

  $actual = Get-Content -LiteralPath "$project/observed.json" -Raw | ConvertFrom-Json -AsHashtable
  $requests = if ($name -ceq 'Initial') { $downloads, $changelog } else { $changelog, $downloads, $changelog }
  if ($actual.Outcome -cne 'Succeeded' -or $actual.Denied.Count -or ($actual.Requests -join '|') -cne ($requests -join '|') -or
    $actual.Ice.Target.PackageIdentifier -cne $id -or $actual.Ice.Target.PackageLocale -cne 'en-US' -or
    $actual.Ice.Target.PackageVersion -cne $case.Version -or $actual.Ice.Target.SourceVersion -cne $case.Version -or $actual.Ice.Lookup.Count -ne 0 -or
    $actual.Ice.RetryRuns -ne 3 -or (($actual.Ice.MissingFields | Sort-Object) -join '|') -cne (($case.Missing | Sort-Object) -join '|')) {
    throw "$name did not follow the expected release lookup and pending policy. Evidence: $project"
  }
  if ($case.RetryNotes) {
    $delivery = $actual.Deliveries[0]
    if ($actual.Deliveries.Count -ne 1 -or $delivery.Outcome -cne 'DryRun' -or $delivery.Target.PackageIdentifier -cne $id -or
      $delivery.Target.PackageVersion -cne $pending -or $delivery.Target.SourceVersion -cne $pending -or $delivery.Target.PackageLocale -cne 'en-US' -or
      $delivery.Values.ReleaseNotes -cne $case.RetryNotes -or $delivery.Values.ReleaseTime -cne $case.RetryDate) {
      throw "$name did not pass the pending version's exact values to real dry delivery. Evidence: $project"
    }
  } elseif ($actual.Deliveries.Count) { throw "$name incorrectly attempted deferred delivery. Evidence: $project" }
  Assert-PublisherManifestSet -Project $project -Fixture $case -InstallerUrl $url
  if ($name -ceq 'Initial') { $snapshot = [ordered]@{ StateFormat = 2; State = $actual.State; IceSnapshot = $actual.Ice } }
  Write-Output "Passed $name ($($case.Version), four dry manifests)."
}
