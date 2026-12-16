# Inputs to the actual task scripts, not alternate implementations of their release logic.
# $id and $urls come from the case and the pinned release state in Replay.Tests.ps1.
function New-ReplayPayload($Path, [switch]$Rebuilt) {
  $members = switch ($id) {
    'Swissbit.iShieldKeyManager' { @{ 'version.txt' = 'v2026.1.2.3'; 'CHANGELOG.md' = "## 2026.1.2.3 2026-01-15`n`nOffline fix" } }
    'Bazwise.FolderSizeExplorer' { @{ 'FolderSizeExplorer.msi' = 'fixture'; 'ReleaseNotes.txt' = "Version 2026.1.2.3 15-January-2026`n`nOffline fix`nVersion 1.0" } }
    'EpicGames.EpicOnlineServices' { @{ 'SDK/Tools/EpicOnlineServicesInstaller.exe' = 'fixture' } }
    'Cjwdev.ADAccountResetTool' { @{ 'AccountResetInstaller.exe' = 'fixture' } }
    'Havysoft.MemBeatle' { @{ 'MB_Install.exe' = 'fixture' } }
    'Havysoft.MemEmotics' { @{ 'ME_Install.exe' = 'fixture' } }
    'H-BAU.ISODESIGN' { @{ 'IsoDesign.msi' = 'fixture' } }
    'ABUS.ABUSKeyManager' { @{ 'fixture/ABUS_SKM_Install.exe' = 'fixture' } }
    'H-BAU.FERBOXDesign' {
      $inner = [IO.MemoryStream]::new()
      try {
        $archive = [IO.Compression.ZipArchive]::new($inner, 'Create', $true)
        try {
          $entry = $archive.CreateEntry('files.txt')
          $entry.LastWriteTime = [DateTimeOffset]'2026-01-15T12:00:00Z'
          $writer = [IO.StreamWriter]::new($entry.Open())
          try { $writer.Write("DisplayVersion`r`n2026.1.2.3") } finally { $writer.Dispose() }
        } finally { $archive.Dispose() }
        @{ 'FERBOX_DESIGN_fixture.EXE' = $inner.ToArray() }
      } finally { $inner.Dispose() }
    }
    'Autodesk.SingleSignOn' { @{ 'AdSSO.msi' = 'fixture' } }
    'Netkiosk.EdgeKiosk.Basic' { @{ 'nested.exe' = 'fixture' } }
    'VectraCor.CardioView' { @{ 'CardioView.msi' = 'fixture' } }
    default {
      if ($prior.Installer[0].NestedInstallerFiles) { @{ $prior.Installer[0].NestedInstallerFiles[0].RelativeFilePath = 'fixture' } }
    }
  }
  if (!$members) { [IO.File]::WriteAllText($Path, ($Rebuilt ? 'offline rebuilt installer bytes' : 'offline installer bytes')); return }
  if ($Rebuilt) { $members['build.txt'] = 'changed bytes' }
  $zip = [IO.Compression.ZipFile]::Open($Path, 'Create')
  try {
    foreach ($key in $members.Keys | Sort-Object) {
      $entry = $zip.CreateEntry($key)
      $entry.LastWriteTime = [DateTimeOffset]'2026-01-15T12:00:00Z'
      $stream = $entry.Open()
      try {
        $bytes = $members[$key] -is [byte[]] ? $members[$key] : [Text.Encoding]::UTF8.GetBytes($members[$key])
        $stream.Write($bytes)
      } finally { $stream.Dispose() }
    }
  } finally { $zip.Dispose() }
}

function Initialize-ReplaySources {
  $depExports = @{}
  switch -Wildcard ($id) {
    'Digiarty.WinxvideoAI' {
      $val = @{ '2026.1.2.3' = @{ ReleaseTime = '2026-01-15'; ReleaseNotesEn = 'Offline fix'; ReleaseNotesZh = 'Offline fix ZH' } }
      $Global:DumplingsStorage.DigiartyWinxvideoAI = $val
      $depExports['#Digiarty.WinxvideoAI'] = @{ DigiartyWinxvideoAI = $val }
    }
    'KIR.*' {
      $html = "<div class='drivers__text'>SzafirHost 32-bit</div><a class='drivers__link' href='$($urls[0])'>x86</a><div class='drivers__text'>SzafirHost 64-bit</div><a class='drivers__link' href='$($urls[1])'>x64</a>"
      $Global:DumplingsStorage.KIRDownloadPage = $html | ConvertFrom-Html
      $depExports['#KIR'] = @{ KIRDownloadPage = $html }
    }
    'H-BAU.*' {
      $html = "<a class='figure__cover-link' href='$($urls[0])'>file</a>"
      $Global:DumplingsStorage.PohlConDownloadPage = $html | ConvertFrom-Html
      $depExports['#PohlCon'] = @{ PohlConDownloadPage = $html }
    }
    'JORDAHL.*' {
      $html = "<a class='figure__cover-link' href='$($urls[0])'>file</a>"
      $Global:DumplingsStorage.PohlConDownloadPage = $html | ConvertFrom-Html
      $depExports['#PohlCon'] = @{ PohlConDownloadPage = $html }
    }
    'VictronEnergy.*' {
      $cat = @(@{ title = 'Impulse PC software'; id = 'fixture' })
      $api = 'https://example.invalid/'
      $web = 'https://www.victronenergy.com/'
      $Global:DumplingsStorage.VictronEnergySoftwareCatalog = $cat
      $Global:DumplingsStorage.VictronEnergySoftwareApiPrefix = $api
      $Global:DumplingsStorage.VictronEnergyWebsitePrefix = $web
      $depExports['#VictronEnergy'] = @{
        VictronEnergySoftwareCatalog   = $cat
        VictronEnergySoftwareApiPrefix = $api
        VictronEnergyWebsitePrefix     = $web
      }
    }
  }
  $Global:DumplingsSessionStorage = @{ TaskDependencyExports = $depExports }
}

function Get-RedirectedUrl($Uri) { if ($id -eq 'KIR.SzafirHost') { return $Uri }; $urls[0] }
function Invoke-PlaywrightFetch($Uri, [switch]$Stealth, [switch]$Headless) {
  if ($id -ne 'Autodesk.SingleSignOn') { throw "Unexpected browser request: $Uri" }
  "<a href='$($urls[0])'>download</a>"
}
function Get-WinGetWinINetResponseHeader($Uri, $Method) {
  if ($id -ne 'VokeLine.VokeLine') { throw "Unexpected task header request: $Uri" }
  @{ Headers = @{ 'Content-Disposition' = 'attachment; filename="VokeLine-2026.1.2.3-windows-x86_64-setup.exe"' } }
}
function Invoke-GitHubApi($Uri) {
  if ($id -ne 'wesmar.WSA-Next') { throw "Unexpected API request: $Uri" }
  @{ body = "## Changes`n`nOffline fix"; assets = @(@{ name = 'WSA-Next.msi'; created_at = [datetime]'2026-01-15T12:00:00Z' }); html_url = 'https://example.invalid/notes' }
}
function Invoke-RestMethod($Uri) {
  switch ($id) {
    'IDmelon.IDmelonPairingTool' { return @{ apps = @(@{ id = 'pairingtool'; platforms = @(@{ title = 'Windows'; versions = @(@{ title = 'Stable'; link = $urls[0] }); changeLog = @(@{ version = '2026.1.2'; date = '2026-01-15'; description = 'Offline fix' }) }) }) } }
    'MacPawWay.ClearVPN' { return @{ enclosure = @{ url = $urls[0] }; pubDate = '2026-01-15T12:00:00Z'; description = '<div lang="en">Offline fix</div>' } }
    'VictronEnergy.ImpulseChargerTool' { return @{ sections = @{ accordion = @{ links = @(@{ label = 'Impulse PC software'; url = $urls[0] }) } } } }
    default { throw "Unexpected REST request: $Uri" }
  }
}
function Invoke-WebRequest($Uri) {
  switch ($id) {
    '360.NamiWork.Enterprise' {
      if ($Uri -like '*/index-*') { return @{ Content = 'assets/src-fixture.js' } }
      if ($Uri -like '*/src-*') { return @{ Content = $urls[0] } }
      return @{ Content = 'assets/index-fixture.js' }
    }
    'Ardisk.Ardisk' { return @{ Links = @(@{ href = $urls[0] }) } }
    'EpicGames.EpicOnlineServices' { return @{ Content = '"archive_type":"sdk","archive_id":948' } }
    'Netkiosk.EdgeKiosk.Basic' { return @{ Links = @(@{ href = $urls[0] }) } }
    'Oasys.LSDYNAEnvironment' { return @{ Links = @(@{ href = $urls[0] }) } }
    'Sync.Sync' { return @{ Links = @(@{ href = '/download/win/5.0.40/sync-installer.exe' }) } }
    'VokeLine.VokeLine' { return "<a download='fixture-windows-x86_64-setup.exe' href='$($urls[0])'>download</a>" }
    'Alibaba.Taobao' { return '<div id="detailContent"><p><strong>V2026.1.2.3</strong> 2026.01.15</p><p>Offline fix</p></div>' }
    'ALLPlayer.ALLPlayer' { return '<div><h2>2026.1.2.3</h2></div><p><time datetime="2026-01-15">date</time></p><p>Offline fix</p>' }
    'AstuteGraphics.AstuteManager' { return '<div class="card"><div class="card-header">Version 2026.1.2.3 January 15th, 2026</div><p>Offline fix</p></div>' }
    'BakkerElkhuizen.WorkAndMove' {
      $body = if ($Uri -eq 'https://example.invalid/detail.md') { "# Notes`n`nOffline fix" } else { '<table><tbody><tr><td>2026.1.2.3</td><td>15-01-2026</td><td><a href="https://example.invalid/detail.md">notes</a></td></tr></tbody></table>' }
      return [pscustomobject]@{ RawContentStream = [IO.MemoryStream]::new([Text.Encoding]::UTF8.GetBytes($body)) }
    }
    'Cjwdev.ADAccountResetTool' {
      if ($Uri -like '*VersionHistory.txt') { return @{ RawContentStream = [IO.MemoryStream]::new([Text.Encoding]::UTF8.GetBytes("Version 2026.1.2.3`nOffline fix`nVersion 1.0")) } }
      return @{ Links = @(@{ href = $urls[0] }) }
    }
    'Piriform.CCleaner' { return '<h6>v2026.1.2 15 January 2026</h6><p>Offline fix</p>' }
    'Untis.Untis.2026' { return '<h2>2026.1.2 15.01.2026</h2><p>Offline fix</p>' }
    default { throw "Unexpected web request: $Uri" }
  }
}
