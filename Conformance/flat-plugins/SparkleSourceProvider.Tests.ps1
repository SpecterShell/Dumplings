#Requires -Version 7.4
# SPDX-License-Identifier: MIT

Describe 'Sparkle appcast source provider' {
  BeforeAll {
    $Repo = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '../..')).FullName
    $Stage = & (Join-Path $Repo 'Utilities/Testing/New-DumplingsPluginStage.ps1') `
      -Destination (Join-Path $TestDrive 'Sparkle standalone stage') -Plugin 'Source.Sparkle'
    $Relocated = Join-Path $TestDrive 'relocated Sparkle stage'
    Move-Item -LiteralPath $Stage.FullName -Destination $Relocated
    $Proof = Join-Path $PSScriptRoot 'Source.Sparkle/Invoke-FixtureReplay.ps1'
    $Pwsh = Join-Path $PSHOME (Get-Process -Id $PID).MainModule.ModuleName

    $Checkout = & $Pwsh -NoLogo -NoProfile -NonInteractive -File $Proof -Repo $Repo
    if ($LASTEXITCODE) { throw "Checkout appcast replay exited with $LASTEXITCODE." }
    $Staged = & $Pwsh -NoLogo -NoProfile -NonInteractive -File $Proof -Repo $Repo -Stage $Relocated
    if ($LASTEXITCODE) { throw "Staged appcast replay exited with $LASTEXITCODE." }
    $Feed = $Staged | ConvertFrom-Json -AsHashtable
  }

  It 'matches complete checkout results in a relocated minimal stage' {
    $Staged | Should -BeExactly $Checkout
  }

  It 'matches the legacy Mp3tag candidate although the feed lists beta first' {
    $Feed.Rss.Items.Count | Should -Be 3
    $Feed.Rss.Items[0].Categories[0] | Should -BeExactly 'appcast-beta'
    $Feed.Rss.Items[0].Enclosures[0].Version | Should -BeExactly '3.37.1-beta.4'
    $Feed.Candidate.Version | Should -BeExactly '3.37'
    $Feed.Candidate.X64 | Should -BeExactly 'https://download.mp3tag.de/mp3tag-v3.37-x64-setup.exe'
    $Feed.Candidate.X86 | Should -BeExactly 'https://download.mp3tag.de/mp3tag-v3.37-setup.exe'
    ([datetime]$Feed.Candidate.ReleaseTime).ToUniversalTime() | Should -Be ([datetime]'2026-11-06T10:30:00Z').ToUniversalTime()
  }

  It 'preserves Atom categories, full and delta enclosures and note-only items' {
    $Feed.Atom.Items.Count | Should -Be 2
    $Entry = $Feed.Atom.Items[0]
    $Entry.Categories | Should -Be @('stable', 'windows')
    $Entry.Version | Should -BeExactly '2041'
    $Entry.ShortVersionString | Should -BeExactly '2.4.1'
    $Entry.Description | Should -BeExactly '<p>Startup fixes</p>'
    $Entry.ReleaseNotesUrl | Should -BeExactly 'notes/2.4.1.html'
    $Entry.Enclosures.Url | Should -Be @('files/x64-full.exe', 'files/x64-delta.bin')
    $Entry.Enclosures[0].OS | Should -BeExactly 'windows'
    $Entry.Enclosures[0].DeltaFrom | Should -BeNullOrEmpty
    $Entry.Enclosures[1].DeltaFrom | Should -BeExactly '2040'
    $Feed.Atom.Items[1].Title | Should -BeExactly 'Service notice'
    $Feed.Atom.Items[1].Enclosures | Should -BeNullOrEmpty
  }
}
