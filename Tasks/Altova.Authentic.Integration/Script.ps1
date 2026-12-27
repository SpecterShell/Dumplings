param($Context)

function Read-Installer {
  foreach ($Installer in $Context.CurrentState.Installer) {
    Write-DumplingsTaskLog -Context $Context -Level Verbose -Message "Processing $($Installer.InstallerLocale) $($Installer.Architecture) installer"

    $Context.InstallerFiles[$Installer.InstallerUrl] = $InstallerFile = Get-TempFile -Uri $Installer.InstallerUrl
    $InstallerFileExtracted = New-TempFolder
    7z.exe e -aoa -ba -bd -y '-t#' -o"${InstallerFileExtracted}" $InstallerFile '*.cab' | Out-Host
    $InstallerFile2 = Join-Path $InstallerFileExtracted '*.cab' | Get-Item -Force | Select-Object -First 1
    $InstallerFile2Extracted = New-TempFolder
    7z.exe e -aoa -ba -bd -y -o"${InstallerFile2Extracted}" $InstallerFile2 '*.msi' | Out-Host
    $InstallerFile3 = Join-Path $InstallerFile2Extracted '*.msi' | Get-Item -Force | Select-Object -First 1
    # Version
    Import-DumplingsPlugin 'Installer.MSI'
    $Context.CurrentState.Version = $InstallerFile3 | Read-ProductVersionFromMsi
    # Dependencies
    $Installer.Dependencies = [ordered]@{
      PackageDependencies = @(
        [ordered]@{
          PackageIdentifier = "Altova.Authentic.$($Context.CurrentState.Version.Split('.')[0]).Enterprise"
          MinimumVersion    = $Context.CurrentState.Version
        }
      )
    }
    # ProductCode
    $Installer.ProductCode = $InstallerFile3 | Read-ProductCodeFromMsi

    Remove-Item -Path $InstallerFile2Extracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
    Remove-Item -Path $InstallerFileExtracted -Recurse -Force -ErrorAction 'Continue' -ProgressAction 'SilentlyContinue'
  }
}

function Get-ReleaseNotes {
  try {
    $Object3 = Invoke-WebRequest -Uri 'https://www.altova.com/releasenotes/getnotes' -Method Post -Body @{
      category = 'desktop'
      product  = 'Authentic'
      version  = [regex]::Match($Context.CurrentState.Installer[0].InstallerUrl, '/v(\d+(r\d+)?(sp\d+)?)/').Groups[1].Value
    } | ConvertFrom-Html

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $Object3.SelectNodes('/table/tbody/tr').ForEach({ "[$($_.SelectSingleNode('./td[@class="component"]').InnerText)] $($_.SelectSingleNode('./td[@class="summary"]').InnerText)" }) | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

$Object1 = Invoke-WebRequest -Uri 'https://www.altova.com/thankyou?ProductCode=AD&EditionCode=XX&InstallerType=IntegrationPackage&Lang=en&OperatingSystem=win32'

# Installer
$InstallerUrl = $Object1.Links.Where({ try { $_.href.EndsWith('.exe') } catch {} }, 'First')[0].href
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'en'
  Architecture    = 'x86'
  InstallerUrl    = $InstallerUrl
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'en'
  Architecture    = 'x64'
  InstallerUrl    = $InstallerUrl -replace '\.exe$', '_x64.exe'
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'de'
  Architecture    = 'x86'
  InstallerUrl    = $InstallerUrl -replace '/en/', '/de/' -replace '\.exe$', '_DE.exe'
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'de'
  Architecture    = 'x64'
  InstallerUrl    = $InstallerUrl -replace '/en/', '/de/' -replace '\.exe$', '_x64_DE.exe'
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'es'
  Architecture    = 'x86'
  InstallerUrl    = $InstallerUrl -replace '/en/', '/es/' -replace '\.exe$', '_ES.exe'
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'es'
  Architecture    = 'x64'
  InstallerUrl    = $InstallerUrl -replace '/en/', '/es/' -replace '\.exe$', '_x64_ES.exe'
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'fr'
  Architecture    = 'x86'
  InstallerUrl    = $InstallerUrl -replace '/en/', '/fr/' -replace '\.exe$', '_FR.exe'
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'fr'
  Architecture    = 'x64'
  InstallerUrl    = $InstallerUrl -replace '/en/', '/fr/' -replace '\.exe$', '_x64_FR.exe'
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'ja'
  Architecture    = 'x86'
  InstallerUrl    = $InstallerUrl -replace '/en/', '/jp/' -replace '\.exe$', '_JP.exe'
}
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'ja'
  Architecture    = 'x64'
  InstallerUrl    = $InstallerUrl -replace '/en/', '/jp/' -replace '\.exe$', '_x64_JP.exe'
}

$Object2 = Invoke-WebRequest -Uri $Context.CurrentState.Installer[0].InstallerUrl -Method Head
# Hash
$Context.CurrentState.Hash = $Object2.Headers.'x-amz-meta-sha256'[0]

# Case 0: Force submit the manifest
if ($Global:DumplingsPreference.Contains('Force')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'Skip checking states'

  Read-Installer
  Get-ReleaseNotes

  Show-DumplingsTaskState -Context $Context
  Write-DumplingsTaskState -Context $Context
  Send-DumplingsTaskMessage -Context $Context -FollowLog
  $SubmissionOptions = [ordered]@{}
  if ($Context.CurrentState.Version.Split('.')[0] -ne ($Context.Config.WinGetIdentifier.Split('.') -match '20\d{2}')) {
    $SubmissionOptions['WinGetNewPackageIdentifier'] = $Context.Config.WinGetIdentifier -replace '20\d{2}', $Context.CurrentState.Version.Split('.')[0]
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'PackageName'
      Value  = { $_ -replace '20\d{2}', $Context.CurrentState.Version.Split('.')[0] }
    }
  }
  Submit-DumplingsTaskManifest -Context $Context -SubmissionOptions $SubmissionOptions
  return
}

# Case 1: The task is new
if ($Context.Status.Contains('New')) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'New task'

  Read-Installer
  Get-ReleaseNotes

  Show-DumplingsTaskState -Context $Context
  Write-DumplingsTaskState -Context $Context
  return
}

# Case 2: The hash is unchanged
if ($Context.CurrentState.Hash -eq $Context.LastState.Hash) {
  Write-DumplingsTaskLog -Context $Context -Level Info -Message "The version $($Context.LastState.Version) from the last state is the latest"
  return
}

Read-Installer

# Case 3: The current state has an invalid version
if ([string]::IsNullOrWhiteSpace($Context.CurrentState.Version)) {
  throw 'The current state has an invalid version'
}

Get-ReleaseNotes

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
$SubmissionOptions = [ordered]@{}
if (($TaskUpdate.StatusFlags -join '|') -notmatch 'Updated|Rollbacked') {
  # The hash changed without a version change
  Write-DumplingsTaskLog -Context $Context -Level Info -Message 'The hash has changed, but the version is not'
  $SubmissionOptions['IgnorePRCheck'] = $true
}

Show-DumplingsTaskState -Context $Context
Write-DumplingsTaskState -Context $Context
Send-DumplingsTaskMessage -Context $Context -FollowLog
if ($Context.CurrentState.Version.Split('.')[0] -ne ($Context.Config.WinGetIdentifier.Split('.') -match '20\d{2}')) {
  $SubmissionOptions['WinGetNewPackageIdentifier'] = $Context.Config.WinGetIdentifier -replace '20\d{2}', $Context.CurrentState.Version.Split('.')[0]
  $Context.CurrentState.Locale += [ordered]@{
    Locale = 'en-US'
    Key    = 'PackageName'
    Value  = { $_ -replace '20\d{2}', $Context.CurrentState.Version.Split('.')[0] }
  }
}
Submit-DumplingsTaskManifest -Context $Context -SubmissionOptions $SubmissionOptions
