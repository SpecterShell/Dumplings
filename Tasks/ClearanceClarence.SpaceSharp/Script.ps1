# SpaceSharp is a Velopack application: every release publishes releases.win.json and
# releases.win-x86.json next to the installers, and the newest Full asset in each feed is the
# version authority. The feed only names the .nupkg payloads, so the Setup.exe URL is rebuilt from
# that version under the release tag path and stays version-qualified rather than rolling.
$FeedUrlX64 = 'https://github.com/SpaceSharpApp/SpaceSharp/releases/latest/download/releases.win.json'
$FeedUrlX86 = 'https://github.com/SpaceSharpApp/SpaceSharp/releases/latest/download/releases.win-x86.json'

function Select-VelopackFull {
  param([string]$Uri, [string]$Rid)

  $Feed = Invoke-RestMethod -Uri $Uri
  $Full = @($Feed.Assets) |
    Where-Object { $_.Type -eq 'Full' -and $_.PackageId -eq 'SpaceSharp' -and $_.FileName -like "*-win-$Rid-full.nupkg" } |
    Sort-Object -Property { [ChunkVersion]$_.Version } -Descending |
    Select-Object -First 1
  if (-not $Full) {
    throw "The Velopack feed $Uri has no SpaceSharp Full asset for win-$Rid."
  }

  return $Full
}

$FullX64 = Select-VelopackFull -Uri $FeedUrlX64 -Rid 'x64'
$FullX86 = Select-VelopackFull -Uri $FeedUrlX86 -Rid 'x86'

$Version = [string]$FullX64.Version
if ([string]$FullX86.Version -ne $Version) {
  throw "The win-x64 feed reports $($FullX64.Version) but the win-x86 feed reports $($FullX86.Version)."
}

# Version
$this.CurrentState.Version = $Version

$InstallerUrlX64 = "https://github.com/SpaceSharpApp/SpaceSharp/releases/download/$Version/SpaceSharp-win-x64-Setup.exe"
$InstallerUrlX86 = "https://github.com/SpaceSharpApp/SpaceSharp/releases/download/$Version/SpaceSharp-win-x86-Setup.exe"

# Installer
$this.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerType        = 'exe'
  Scope                = 'user'
  InstallModes         = @('interactive', 'silent')
  InstallerSwitches    = [ordered]@{
    Silent             = '--silent'
    SilentWithProgress = '--silent'
    InstallLocation    = '--installto "<INSTALLPATH>"'
    Log                = '--log "<LOGPATH>"'
  }
  ProductCode          = 'SpaceSharp'
  InstallationMetadata = [ordered]@{ DefaultInstallLocation = '%LocalAppData%\SpaceSharp' }
  InstallerUrl         = $InstallerUrlX64
}
$this.CurrentState.Installer += [ordered]@{
  Architecture         = 'x86'
  InstallerType        = 'exe'
  Scope                = 'user'
  InstallModes         = @('interactive', 'silent')
  InstallerSwitches    = [ordered]@{
    Silent             = '--silent'
    SilentWithProgress = '--silent'
    InstallLocation    = '--installto "<INSTALLPATH>"'
    Log                = '--log "<LOGPATH>"'
  }
  ProductCode          = 'SpaceSharp'
  InstallationMetadata = [ordered]@{ DefaultInstallLocation = '%LocalAppData%\SpaceSharp' }
  InstallerUrl         = $InstallerUrlX86
}

# The release also ships WiX MSIs. They install the same per-user Velopack payload, and the only
# visible ARP entry is the HKCU key "MSI:SpaceSharp" written by the MSI custom actions, so the MSI
# installers carry that ProductCode and an exe-shaped AppsAndFeaturesEntries entry. ALLUSERS=2 means
# no Scope field.
foreach ($Rid in 'x64', 'x86') {
  $this.CurrentState.Installer += [ordered]@{
    Architecture           = $Rid
    InstallerType          = 'wix'
    InstallerUrl           = "https://github.com/SpaceSharpApp/SpaceSharp/releases/download/$Version/SpaceSharp-win-$Rid.msi"
    InstallerSwitches      = [ordered]@{ InstallLocation = 'INSTALLFOLDER="<INSTALLPATH>"' }
    ProductCode            = 'MSI:SpaceSharp'
    AppsAndFeaturesEntries = @([ordered]@{ InstallerType = 'exe' })
  }
}

switch -Regex ($this.Check()) {
  'New|Changed|Updated' {
    # The feed SHA256 belongs to the inner .nupkg, not to the Setup.exe container, so identity is
    # confirmed from the downloaded launcher: its embedded Velopack nuspec must carry the feed version.
    $this.InstallerFiles[$InstallerUrlX64] = $InstallerFileX64 = Get-TempFile -Uri $InstallerUrlX64
    $this.InstallerFiles[$InstallerUrlX86] = $InstallerFileX86 = Get-TempFile -Uri $InstallerUrlX86

    foreach ($Probe in @(
        @{ Rid = 'x64'; Path = $InstallerFileX64 },
        @{ Rid = 'x86'; Path = $InstallerFileX86 }
      )) {
      $NuspecVersion = [string](Get-SquirrelInfo -Path $Probe.Path).Nuspec.Version
      if ($NuspecVersion -ne $Version) {
        throw "The Velopack feed reports $Version but the win-$($Probe.Rid) Setup.exe carries $NuspecVersion."
      }
    }

    try {
      # ReleaseTime
      $Release = Invoke-GitHubApi -Uri "https://api.github.com/repos/SpaceSharpApp/SpaceSharp/releases/tags/$Version"
      $this.CurrentState.ReleaseTime = $Release.published_at.ToUniversalTime()
    } catch {
      $_ | Out-Host
      $this.Log($_, 'Warning')
    }

    try {
      # ReleaseNotes. The release body is the publisher's own change text. The closing contributor
      # section describes tests and build scaffolding rather than product changes, so it is dropped
      # before conversion instead of being carried into every locale document.
      $Release ??= Invoke-GitHubApi -Uri "https://api.github.com/repos/SpaceSharpApp/SpaceSharp/releases/tags/$Version"
      $Body = [string]$Release.body
      $Cut = $Body.IndexOf('### For contributors', [StringComparison]::Ordinal)
      if ($Cut -gt 0) {
        $Body = $Body.Substring(0, $Cut).TrimEnd()
      }

      $ReleaseNotes = $Body | Convert-MarkdownToHtml -Extensions 'advanced', 'emojis', 'hardlinebreak' | Get-TextContent | Format-Text
      if ([string]::IsNullOrWhiteSpace($ReleaseNotes)) {
        throw 'The release body has no product changes left after filtering.'
      }

      # ReleaseNotes
      $this.CurrentState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotes
      }

      # ReleaseNotesUrl
      $this.CurrentState.Locale += [ordered]@{
        Key   = 'ReleaseNotesUrl'
        Value = $Release.html_url
      }
    } catch {
      $_ | Out-Host
      $this.Log($_, 'Warning')
    }

    $this.Print()
    $this.Write()
  }
  'Changed|Updated' {
    $this.Message()
  }
  'Updated' {
    $this.Submit()
  }
}
