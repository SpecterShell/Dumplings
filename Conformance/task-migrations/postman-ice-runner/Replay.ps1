#Requires -Version 7.6
<#
.SYNOPSIS
  Replay real Postman task discovery and scheduled Ice retries through Core offline.
.PARAMETER Case
  One or more cases to run. Defaults to all cases.
#>
[CmdletBinding()]
param (
  [ValidateSet('UnchangedSource', 'NewerSource', 'MismatchedRetry', 'ForcedCursor')]
  [string[]]$Case = @('UnchangedSource', 'NewerSource', 'MismatchedRetry', 'ForcedCursor')
)

$ErrorActionPreference = 'Stop'
Import-Module powershell-yaml -RequiredVersion 0.4.12
$repo = (Resolve-Path -LiteralPath "$PSScriptRoot/../../..").ProviderPath
$packages = @(
  @{ Id = 'Postman.Postman'; Architecture = 'x64'; Platform = 'windows_64' }
  @{ Id = 'Postman.Postman.arm64'; Architecture = 'arm64'; Platform = 'windows_arm64' }
)
$cursor = '12.39.1'
$pending = '12.39.2'
$forcedCursor = '12.39.3'
$accepted = '12.39.4'
$newer = '12.40.0'
$lateNotes = 'Late notes for the pending release.'
$acceptedNotes = 'Notes from replaying the accepted release.'
$newNotes = 'Notes for the newer release.'
$lateTime = '2026-01-16T00:30:00+02:00'
$acceptedTime = '2026-01-18T00:30:00+02:00'
$newTime = '2026-01-19T09:00:00+02:00'

function Get-ReplayInstallerUrl ($Package, $Version) {
  "https://downloads.example.invalid/postman/$Version/$($Package.Platform).exe"
}

function Get-ReplayInstallerHash ($Url) {
  [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes("fixture:$Url")))
}

function Get-ReplayResponse ($Package, $Version, $Time, $Notes) {
  @{
    Status = 200
    Body   = @{
      version = $Version; url = Get-ReplayInstallerUrl $Package $Version
      pub_date = $Time; notes = @{ 'Release Notes' = $Notes } | ConvertTo-Json -Compress
    }
  }
}

function Get-ReferenceDirectory ($Project, $Id) {
  Join-Path -Path $Project -ChildPath 'reference/manifests/p' -AdditionalChildPath $Id.Replace('.', '/'), $pending
}

function Write-ReplayReference ($Project, $Package) {
  $id = $Package.Id
  $dir = (New-Item -ItemType Directory -Path (Get-ReferenceDirectory $Project $id) -Force).FullName
  $url = Get-ReplayInstallerUrl $Package $pending
  $documents = [ordered]@{
    'installer'    = [ordered]@{
      ManifestType = 'installer'; InstallerType = 'exe'; InstallModes = @('silent')
      InstallerSwitches = @{ Silent = '/S'; SilentWithProgress = '/S' }
      Installers        = @([ordered]@{ Architecture = $Package.Architecture; InstallerUrl = $url; InstallerSha256 = Get-ReplayInstallerHash $url })
    }
    'locale.en-US' = [ordered]@{
      ManifestType = 'defaultLocale'; PackageLocale = 'en-US'; Publisher = 'Offline fixture publisher'; PackageName = 'Offline Postman fixture'
      License = 'Proprietary'; ShortDescription = 'Synthetic reference manifest for Postman Ice replay.'
    }
    'locale.zh-CN' = [ordered]@{ ManifestType = 'locale'; PackageLocale = 'zh-CN'; Description = 'Unaffected secondary locale.' }
    ''             = [ordered]@{ ManifestType = 'version'; DefaultLocale = 'en-US' }
  }
  foreach ($suffix in $documents.Keys) {
    $mapping = [ordered]@{ PackageIdentifier = $id; PackageVersion = $pending }
    foreach ($field in $documents[$suffix].Keys) { $mapping[$field] = $documents[$suffix][$field] }
    $mapping['ManifestVersion'] = '1.6.0'
    $name = if ($suffix) { "$id.$suffix.yaml" } else { "$id.yaml" }
    $mapping | ConvertTo-Yaml -OutFile (Join-Path $dir $name)
  }
}

function Write-ReplayTaskState ($TaskPath, $Package, $AcceptedCursor) {
  $target = [ordered]@{
    PackageIdentifier   = $Package.Id
    PackageVersion      = $pending
    SourceVersion       = $pending
    PackageLocale       = 'en-US'
    PublicationBindings = @([ordered]@{ TargetId = 'offline-pub' })
  }
  $lookup = [ordered]@{ channel = 'stable'; platform = $Package.Platform; currentVersion = $cursor }
  $fields = @('ReleaseTime', 'ReleaseNotes')
  foreach ($version in $pending, $accepted) {
    $isPending = $version -ceq $pending
    $number = $isPending ? 1 : 2
    $snapshot = [ordered]@{
      StateFormat = 2; SourceInputCursor = $isPending ? $cursor : $AcceptedCursor
      State = [ordered]@{
        Version   = $version
        Installer = @([ordered]@{ Architecture = $Package.Architecture; InstallerUrl = Get-ReplayInstallerUrl $Package $version })
        Locale    = @()
      }
    }
    if ($isPending) {
      $snapshot['IceSnapshot'] = [ordered]@{ Target = $target; Lookup = $lookup; Fields = $fields; RetryRuns = 3; MissingFields = $fields }
    }
    $snapshot | ConvertTo-Yaml -OutFile (Join-Path $TaskPath "Log_$number.yaml")
  }
  [ordered]@{
    StateFormat = 2; SnapshotId = 2
    Comparison = [ordered]@{ Version = $accepted; InstallerUrls = @(Get-ReplayInstallerUrl $Package $accepted); InstallerTracking = $null }
  } | ConvertTo-Yaml -OutFile (Join-Path $TaskPath 'State.yaml')
  [ordered]@{
    PendingMetadata   = @([ordered]@{
        SnapshotId = 1; Target = $target; Lookup = $lookup; PendingFields = $fields
        RemainingRuns = 1; Values = [ordered]@{}; LastRunId = 'fixture-previous-run'
      })
    UnrelatedTaskData = 'Keep this value unchanged.'
  } | ConvertTo-Yaml -OutFile (Join-Path $TaskPath 'Data.yaml')
}

function Initialize-ReplayProject ($Project, $Scenario) {
  $core = (New-Item -ItemType Directory -Path (Join-Path $Project 'Core') -Force).FullName
  Copy-Item -LiteralPath "$repo/Core/Index.ps1", "$repo/Core/Worker.ps1", "$repo/Core/Assets", "$repo/Core/Libraries" -Destination $core -Recurse
  $hooks = (New-Item -ItemType Directory -Path (Join-Path $Project 'Modules/Replay/Hooks') -Force).FullName
  Copy-Item -LiteralPath "$PSScriptRoot/WorkerStarting.ps1", "$PSScriptRoot/TaskCompleted.ps1" -Destination $hooks
  $null = & "$PSScriptRoot/../New-ReplayRunnerPreset.ps1" -Project $Project -Plugin Task.Package, Content.Format

  $requests = [ordered]@{}
  # Distinguish the saved request cursor from the previous release in history.
  $acceptedCursor = ($Scenario -ceq 'ForcedCursor') ? $forcedCursor : $pending
  foreach ($package in $packages) {
    $id = $package.Id
    $platform = $package.Platform
    $task = (New-Item -ItemType Directory -Path (Join-Path -Path $Project -ChildPath 'Tasks' -AdditionalChildPath $id) -Force).FullName
    Copy-Item -LiteralPath "$repo/Tasks/$id/Config.yaml", "$repo/Tasks/$id/Script.ps1", "$repo/Tasks/$id/Ice.ps1" -Destination $task
    Write-ReplayTaskState $task $package $acceptedCursor
    Write-ReplayReference $Project $package
    $newResponse = Get-ReplayResponse -Package $package -Version $newer -Time $newTime -Notes 'Notes for the **newer** release.'
    $requests["${platform}:$cursor"] = if ($Scenario -ceq 'MismatchedRetry') { $newResponse }
    else { Get-ReplayResponse -Package $package -Version $pending -Time $lateTime -Notes 'Late notes for the **pending** release.' }
    $requests["${platform}:$accepted"] = if ($Scenario -cin 'UnchangedSource', 'ForcedCursor') { @{ Status = 204 } } else { $newResponse }
    $requests["${platform}:$pending"] = @{ Status = 204 }
    if ($Scenario -ceq 'ForcedCursor') {
      $requests["${platform}:$forcedCursor"] = Get-ReplayResponse -Package $package -Version $accepted -Time $acceptedTime -Notes 'Notes from replaying the **accepted** release.'
    }
  }
  $requests | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $Project 'requests.json')
  [ordered]@{
    # Deliberately request persistence to prove that Dry wins for v2 state.
    EnableWrite = $true; SkipInstallerAnalysis = $true; LocalRepoPath = Join-Path $Project 'reference'
    WinGetOriginRepoOwner = 'offline'; WinGetOriginRepoName = 'offline-reference'
    PowerShellModules = @('PowerHTML', 'powershell-yaml')
  } | ConvertTo-Yaml -OutFile (Join-Path $Project 'Preference.yaml')
}

function Get-ReplayInputInventory ($Project) {
  foreach ($file in Get-ChildItem -LiteralPath "$Project/Tasks", "$Project/reference" -File -Recurse -Force | Sort-Object FullName) {
    $path = [IO.Path]::GetRelativePath($Project, $file.FullName)
    "$path|$($file.LinkTarget)|$($file.LastWriteTimeUtc.Ticks)|$((Get-FileHash -LiteralPath $file.FullName).Hash)"
  }
}

function Read-ReplayYaml ($Path) {
  Get-Content -LiteralPath $Path -Raw | ConvertFrom-Yaml -Ordered
}

function Assert-ReplayManifestSet ($Project, $Package, $Expected) {
  $id = $Package.Id
  $sets = @(foreach ($file in Get-ChildItem -LiteralPath "$Project/Outputs" -Filter "$id.installer.yaml" -File -Recurse) {
      [pscustomobject]@{ File = $file; Document = Read-ReplayYaml $file.FullName }
    })
  if ((($sets.Document.PackageVersion | Sort-Object) -join ',') -cne (($Expected.Keys | Sort-Object) -join ',')) {
    throw "$id expected dry manifest versions $($Expected.Keys -join ', '), got $($sets.Document.PackageVersion -join ', ')."
  }
  foreach ($set in $sets) {
    $version = [string]$set.Document.PackageVersion
    $manifestDir = $set.File.DirectoryName
    $locale = Read-ReplayYaml (Join-Path $manifestDir "$id.locale.en-US.yaml")
    $otherLocale = Read-ReplayYaml (Join-Path $manifestDir "$id.locale.zh-CN.yaml")
    $versionDoc = Read-ReplayYaml (Join-Path $manifestDir "$id.yaml")
    $installer = @($set.Document.Installers)
    $expectedUrl = Get-ReplayInstallerUrl $Package $version
    $date = $installer[0].ReleaseDate ?? $set.Document.ReleaseDate
    if ($date -is [datetime]) { $date = $date.ToString('yyyy-MM-dd') }
    if ($installer.Count -ne 1 -or $installer[0].Architecture -cne $Package.Architecture -or
      $installer[0].InstallerUrl -cne $expectedUrl -or $installer[0].InstallerSha256 -cne (Get-ReplayInstallerHash $expectedUrl) -or
      $date -cne $Expected[$version].Date -or $locale.ReleaseNotes -cne $Expected[$version].Notes -or
      $otherLocale.Description -cne 'Unaffected secondary locale.' -or $otherLocale.ReleaseNotes -or
      @($set.Document, $locale, $otherLocale, $versionDoc | Where-Object { $_.PackageIdentifier -cne $id -or $_.PackageVersion -cne $version }).Count) {
      throw "Wrong version, architecture, installer identity, or metadata in the dry manifest set at $manifestDir."
    }
  }
}

$run = [IO.Directory]::CreateTempSubdirectory('Dumplings-Postman-Ice-').FullName
Write-Output "Postman Ice replay evidence: $run"
$failures = [Collections.Generic.List[string]]::new()
foreach ($scenario in $Case | Select-Object -Unique) {
  $project = Join-Path $run $scenario
  try {
    Initialize-ReplayProject -Project $project -Scenario $scenario
    $before = @(Get-ReplayInputInventory $project)
    $before | Set-Content -LiteralPath (Join-Path $project 'inputs-before.txt')
    & "$PSHOME/pwsh" -NoProfile -NonInteractive -File "$PSScriptRoot/Invoke-Core.ps1" -Project $project
    $exitCode = $LASTEXITCODE
    $after = @(Get-ReplayInputInventory $project)
    $after | Set-Content -LiteralPath (Join-Path $project 'inputs-after.txt')
    if (Compare-Object -ReferenceObject $before -DifferenceObject $after -CaseSensitive) {
      throw 'Dry changed the task checkout or the reference manifests.'
    }
    if ($exitCode) { throw "Core replay failed (exit $exitCode)." }

    $expected = [ordered]@{}
    switch -CaseSensitive ($scenario) {
      UnchangedSource { }
      ForcedCursor { $expected[$accepted] = @{ Date = '2026-01-17'; Notes = $acceptedNotes } }
      default { $expected[$newer] = @{ Date = '2026-01-19'; Notes = $newNotes } }
    }
    $files = @(Get-ChildItem -LiteralPath "$project/Outputs" -Filter '*.yaml' -File -Recurse)
    if ($files.Count -ne (4 * $packages.Count * $expected.Count)) { throw 'Unexpected number of dry WinGet manifest documents.' }
    foreach ($package in $packages) {
      $id = $package.Id
      $platform = $package.Platform
      $trace = Get-Content -LiteralPath "$project/$id.json" -Raw | ConvertFrom-Json
      $want = @("$id/Ice.ps1 ${platform}:$cursor", "$id/Script.ps1 ${platform}:$accepted")
      if ($scenario -ceq 'UnchangedSource') { $want += "$id/Script.ps1 ${platform}:$pending" }
      if ($scenario -ceq 'ForcedCursor') { $want += "$id/Script.ps1 ${platform}:$forcedCursor" }
      if ($trace.Outcome -cne 'Succeeded' -or $trace.Denied.Count -or ($trace.Requests -join '|') -cne ($want -join '|')) {
        throw "$id expected $($want -join '; '), got $($trace.Requests -join '; '); blocked effects: $($trace.Denied -join '; ')."
      }
      if ($scenario -ceq 'MismatchedRetry') {
        if ($trace.Deliveries.Count) { throw "$id attempted to deliver notes from the wrong source version." }
      } else {
        $delivery = $trace.Deliveries | Select-Object -First 1
        if ($trace.Deliveries.Count -ne 1 -or $delivery.Outcome -cne 'DryRun' -or $delivery.Error -or
          $delivery.PackageIdentifier -cne $id -or $delivery.PackageLocale -cne 'en-US' -or
          $delivery.PackageVersion -cne $pending -or $delivery.SourceVersion -cne $pending -or
          $delivery.Notes -cne $lateNotes -or [datetimeoffset]$delivery.Time -ne [datetimeoffset]$lateTime) {
          throw "$id did not dry-deliver exactly the pending release metadata: $($trace.Deliveries | ConvertTo-Json -Compress)."
        }
      }
      Assert-ReplayManifestSet -Project $project -Package $package -Expected $expected
    }
    Write-Output "Passed $scenario (both Postman tasks)."
  } catch {
    $failures.Add("${scenario}: $($_.Exception.Message) [$project]")
  }
}
if ($failures.Count) { throw ($failures -join [Environment]::NewLine) }
