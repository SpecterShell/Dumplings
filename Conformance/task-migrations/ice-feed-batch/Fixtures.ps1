#Requires -Version 7.4

# The historical log samples and live title contracts are recorded in Replay.ps1.
$packages = [ordered]@{
  'Tailscale.Tailscale'       = @{ Versions = '1.104.1', '1.104.2', '1.104.4'; Feed = 'https://tailscale.com/changelog/index.xml'; Link = 'https://tailscale.com/changelog/#'; Title = 'Tailscale v{0}'; Variants = 'x86/burn/machine', 'x64/burn/machine', 'arm64/burn/machine', 'x86/wix/machine', 'x64/wix/machine', 'arm64/wix/machine'; Dated = $true }
  'ZedIndustries.Delta'       = @{ Versions = '0.28.0', '0.28.1', '0.28.2'; Feed = 'https://delta.dev/docs/whats-in-the-latest'; Link = 'https://delta.dev/docs/whats-in-the-latest#'; Variants = 'x64/burn/user', 'arm64/burn/user' }
  'SlackTechnologies.Slack'   = @{ Versions = '4.53.280', '4.53.287', '4.53.292'; Feed = 'https://slack.com/release-notes/windows/rss'; Link = 'https://slack.com/release-notes/windows#'; Title = 'Slack {0} (04/12/2026)'; Variants = 'x64/exe/user', 'x64/msix', 'arm64/msix'; Dated = $true }
  'GNU.Octave'                = @{ Versions = '11.1.0', '11.2.0', '11.3.0'; Feed = 'https://octave.org/feed.xml'; Link = 'https://octave.org/news/#'; Title = 'GNU Octave {0} Released'; Variants = 'x64/nullsoft/user', 'x64/nullsoft/machine'; Dated = $true }
  'ej-technologies.JProfiler' = @{ Id = 'ej-technologies.JProfiler.16'; Versions = '16.1', '16.1.1', '16.2'; Feed = 'https://www.ej-technologies.com/feeds/jprofiler'; Link = 'https://www.ej-technologies.com/jprofiler/changelog#'; Title = 'JProfiler Release {0}'; Variants = 'x64/exe/machine'; Dated = $true }
  'Dynare.Dynare'             = @{ Versions = '6.3', '6.4', '6.5'; Feed = 'https://www.dynare.org/feed.xml'; Link = 'https://www.dynare.org/news/#'; Title = 'Dynare {0} Released'; Variants = 'x64/nullsoft/machine'; Dated = $true }
  'den4b.ReNamer'             = @{ Versions = '7.6', '7.7', '7.10'; Feed = 'https://www.den4b.com/news.atom'; Title = 'ReNamer {0}'; Variants = 'x86/inno/machine'; DiscoveryDate = '2026-12-03' }
  'KDE.Haruna'                = @{ Versions = '1.8.0', '1.8.1', '1.9.1'; Feed = 'https://apps.kde.org/haruna/index.xml'; Title = 'Release {0} of Haruna'; Variants = 'x64/nullsoft/user', 'x64/nullsoft/machine' }
}

function Get-FixtureDigest ($Url) {
  [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes("fixture:$Url")))
}

function Get-FixtureInstaller ($Name, $Version) {
  foreach ($variant in $packages[$Name].Variants) {
    $arch, $type, $scope = $variant.Split('/')
    $url = switch ($Name) {
      'Tailscale.Tailscale' {
        $msiArch = $arch -eq 'x64' ? 'amd64' : $arch
        if ($type -eq 'burn') { "https://pkgs.tailscale.com/stable/tailscale-setup-full-$Version.exe" }
        else { "https://pkgs.tailscale.com/stable/tailscale-setup-$Version-$msiArch.msi" }
      }
      'GNU.Octave' { "https://ftpmirror.gnu.org/octave/windows/octave-$Version-w64-installer.exe" }
      'ej-technologies.JProfiler' { "https://download.ej-technologies.com/jprofiler/jprofiler_windows-x64_$Version.exe" }
      'Dynare.Dynare' { "https://www.dynare.org/release/windows/dynare-$Version-win.exe" }
      'den4b.ReNamer' { "https://www.den4b.com/download/renamer/installer/$($Version)?token=winget" }
      'KDE.Haruna' { "https://download.kde.org/stable/haruna/$Version/haruna-$Version-x86_64.exe" }
      default { "https://downloads.example.invalid/$Name/$Version/$arch.$type" }
    }
    $entry = [ordered]@{ Architecture = $arch; InstallerType = $type; InstallerUrl = $url; InstallerSha256 = Get-FixtureDigest $url }
    if ($scope) { $entry.Scope = $scope }
    if ($type -eq 'exe') { $entry.InstallerSwitches = @{ Silent = '/S'; SilentWithProgress = '/S' } }
    $entry
  }
}

function Get-FixtureDiscovery ($Name, $Version, $Installers) {
  $url = $Installers[0].InstallerUrl
  switch ($Name) {
    'Tailscale.Tailscale' {
      $files = @{}
      foreach ($arch in 'x86', 'amd64', 'arm64') { $files["$arch.msi"] = "tailscale-setup-$Version-$arch.msi" }
      @{ 'https://pkgs.tailscale.com/stable/?mode=json&os=windows' = @{ Version = $Version; Installer = $files } }
    }
    'ZedIndustries.Delta' {
      [ordered]@{
        'https://delta.dev/api/releases/stable/latest/asset?asset=delta&os=windows&arch=x86_64'  = @{ version = $Version; url = $url }
        'https://delta.dev/api/releases/stable/latest/asset?asset=delta&os=windows&arch=aarch64' = @{ version = $Version; url = $Installers[1].InstallerUrl }
      }
    }
    'SlackTechnologies.Slack' {
      [ordered]@{
        'https://slack.com/api/desktop.latestRelease?arch=x64&variant=exe'    = @{ version = $Version; download_url = $url }
        'https://slack.com/api/desktop.latestRelease?arch=x64&variant=msix'   = @{ version = $Version; download_url = $Installers[1].InstallerUrl }
        'https://slack.com/api/desktop.latestRelease?arch=arm64&variant=msix' = @{ version = $Version; download_url = $Installers[2].InstallerUrl }
      }
    }
    'GNU.Octave' {
      @{ 'https://ftp.gnu.org/gnu/octave/windows/?C=N;O=D;V=1;F=0;P=*-w64-installer.exe' = "<html><body><ul><li><a href='./'>Parent</a></li><li><a href='octave-$Version-w64-installer.exe'>Installer</a></li></ul></body></html>" }
    }
    'ej-technologies.JProfiler' {
      [ordered]@{
        'https://download.ej-technologies.com/jprofiler/updates16.xml.nextAvailable' = @{ StatusCode = 404 }
        'https://download.ej-technologies.com/jprofiler/updates16.xml'               = "<updateDescriptor><entry targetMediaFileId='223' newVersion='$Version' fileName='jprofiler_windows-x64_$Version.exe' sha256sum='$($Installers[0].InstallerSha256)'/></updateDescriptor>"
      }
    }
    'Dynare.Dynare' { @{ 'https://www.dynare.org/release/windows/' = @{ Links = @(@{ href = "dynare-$Version-win.exe" }) } } }
    'den4b.ReNamer' {
      @{ 'https://www.den4b.com/changelogs/renamer' = "<table><tbody class='changelogVersionBlock' id='v$Version'><tr class='bg-success'><td><strong>$Version</strong></td><td>2026-12-03</td></tr></tbody></table>" }
    }
    'KDE.Haruna' {
      [ordered]@{
        'https://download.kde.org/stable/haruna/'          = @{ Links = @(@{ href = "$Version/" }) }
        "https://download.kde.org/stable/haruna/$Version/" = @{ Links = @(@{ href = "haruna-$Version-x86_64.exe" }) }
      }
    }
  }
}

function Get-FixtureFeed ($Name, $Phase) {
  $package = $packages[$Name]
  $prior, $pending, $newer = $package.Versions
  $entries = switch ($Phase) {
    Initial { @{ Version = $prior; Notes = 'Older fixture notes.'; Label = 'wrong' } }
    Backfill {
      @{ Version = $newer; Notes = 'New release fixture notes.'; Label = 'new' }
      @{ Version = $pending; Notes = 'Recovered pending fixture notes.'; Label = 'pending' }
    }
    WrongVersion {
      @{ Version = "${newer}0"; Notes = 'Wrong newer-prefix notes.'; Label = 'wrong' }
      @{ Version = "${pending}0"; Notes = 'Wrong pending-prefix notes.'; Label = 'wrong' }
    }
  }
  if ($Name -ceq 'ZedIndustries.Delta') {
    # Prefix-only subsection IDs must not count as a version heading or stop a valid section.
    $body = foreach ($e in $entries) { "<h2 id='$($e.Version)'>$($e.Version)</h2><h2 id='$($e.Version)--fixes'>Fixes</h2><p>$($e.Notes)</p>" }
    return @{ Content = $body -join "`n" }
  }
  $body = foreach ($e in $entries) {
    $title = $package.Title -f $e.Version
    $link = "$($package.Link)$($e.Version)"
    $html = "<p>$($e.Notes)</p>"
    $utc = $e.Label -eq 'pending' ? '2026-12-02T22:30:00Z' : '2026-12-04T09:00:00Z'
    $pub = $e.Label -eq 'pending' ? 'Thu, 03 Dec 2026 00:30:00 +0200' : 'Fri, 04 Dec 2026 09:00:00 GMT'
    switch ($Name) {
      'SlackTechnologies.Slack' { "<item><title>$title</title><link>$link</link><pubDate>$pub</pubDate><content:encoded><![CDATA[$html<h3>Downloads</h3><p>Unrelated download links.</p>]]></content:encoded></item>" }
      'Dynare.Dynare' { "<entry><title type='html'>$title</title><link href='$link'/><updated>$utc</updated><content type='html'><![CDATA[$html]]></content></entry>" }
      'den4b.ReNamer' { "<entry><title>$title</title><content type='html'>$([Security.SecurityElement]::Escape($html))</content></entry>" }
      'KDE.Haruna' { "<item><title>$title</title><description>$html</description></item>" }
      default { "<item><title>$title</title><link>$link</link><pubDate>$pub</pubDate><description><![CDATA[$html]]></description></item>" }
    }
  }
  if ($Name -ceq 'Tailscale.Tailscale' -and $Phase -ne 'Backfill') {
    $body = @($body) + "<item><title>Tailscale Kubernetes Operator v$pending</title><description>Wrong Tailscale product.</description></item>"
  }
  "<fixture xmlns:content='http://purl.org/rss/1.0/modules/content/'>$($body -join '')</fixture>"
}
