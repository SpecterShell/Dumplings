#Requires -Version 7.4
# SPDX-License-Identifier: MIT

Describe 'Relocated MSIX partial inspection' -Tag Offline {
  BeforeAll {
    $Repo = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../..')).Path
    $Support = Join-Path $Repo 'Modules/Dumplings.Plugins/Tests/Support'
    . (Join-Path $Support 'TestFixture.ps1')
    . (Join-Path $Support 'MsixHttpRangeTestServer.ps1')
    $Build = Join-Path $Repo 'Utilities/Testing/New-DumplingsPluginStage.ps1'
    $Source = & $Build -Destination "$TestDrive/source" -Plugin Installer.Toolkit, Installer.MSIX, WinGet.Download
    $Stage = Join-Path $TestDrive 'relocated'
    [IO.Directory]::Move($Source.FullName, $Stage)
    $Pwsh = (Get-Process -Id $PID).Path
  }

  It 'completes all three requested groups when the optional signature is absent' {
    $Fixture = Join-Path $TestDrive 'unsigned.msix'
    $Zip = [IO.Compression.ZipFile]::Open($Fixture, 'Create')
    try {
      $Parts = @{
        '[Content_Types].xml' = 'types'
        'AppxBlockMap.xml'    = 'map'
        'AppxManifest.xml'    = '<Package xmlns="http://schemas.microsoft.com/appx/manifest/foundation/windows10"><Identity Name="Example.App" Publisher="CN=Example" Version="1.2.3.4"/></Package>'
      }
      foreach ($Part in $Parts.GetEnumerator()) {
        $Entry = $Zip.CreateEntry($Part.Key).Open()
        try { $Entry.Write([Text.Encoding]::UTF8.GetBytes($Part.Value)) } finally { $Entry.Dispose() }
      }
    } finally { $Zip.Dispose() }

    $Output = & $Pwsh -NoProfile -NonInteractive -WorkingDirectory $TestDrive -Command {
      param($Stage, $Fixture)
      $ErrorActionPreference = 'Stop'
      $null = & "$Stage/Import-Plugins.ps1" -Plugin Installer.Toolkit
      $Family = Import-InstallerFamilyPlugin -Path "$Stage/Plugins/Installer.MSIX/Installer.MSIX.psd1"
      $Registry = New-InstallerFamilyRegistry -Plugin $Family
      $Selected = Invoke-InstallerFamilyOperation -Registry $Registry -Family msix -Path $Fixture -Operation InspectPartial
      $Proof = $Selected.Result
      @{
        Applicability   = $Selected.Applicability
        Status          = $Proof.Status
        Requested       = $Proof.RequestedFields
        Obtained        = $Proof.ObtainedFields
        Unavailable     = $Proof.UnavailableFields
        MetadataFields  = @($Proof.Metadata.PSObject.Properties.Name)
        SignatureSha256 = $Proof.Metadata.SignatureSha256
      } | ConvertTo-Json -Compress
    } -args $Stage, $Fixture 2>&1
    $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
    $Result = ($Output -join "`n") | ConvertFrom-Json
    $Expected = @('Manifest', 'PackageKind', 'SignatureSha256')
    $Result.Applicability | Should -BeExactly 'indeterminate'
    $Result.Status | Should -BeExactly 'Complete'
    $Result.Requested | Should -Be $Expected
    $Result.Obtained | Should -Be $Expected
    $Result.Unavailable | Should -HaveCount 0
    $Result.MetadataFields | Should -Be $Expected
    ($null -eq $Result.SignatureSha256) | Should -BeTrue
  }

  It 'passes a borrowed range stream through the installed native family without probing or leaking the parser' {
    $Fixture = Resolve-DumplingsTestFixturePath 'Installers/MSIX/Chill-Astro.LaminaCalculator/11.28000.16.0/Lamina_11.28000.16.0_x64.msix'
    if (![IO.File]::Exists($Fixture)) {
      Set-ItResult -Skipped -Because "Pinned fixture is not cached: $Fixture"
      return
    }
    (Get-DumplingsTestFixtureHash -Path $Fixture) | Should -BeExactly '05E143326089C6FCDBB3A061059720BC7CC6B9D860E897FAFA3584531BE98710'
    $Server = Start-MSIXHttpTestServer -Path $Fixture
    try {
      $Output = & $Pwsh -NoProfile -NonInteractive -WorkingDirectory $TestDrive -Command {
        param($Stage, $Fixture, $Uri)
        $ErrorActionPreference = 'Stop'
        $null = & "$Stage/Import-Plugins.ps1" -Plugin Installer.Toolkit, WinGet.Download
        $Family = Import-InstallerFamilyPlugin -Path "$Stage/Plugins/Installer.MSIX/Installer.MSIX.psd1"
        if ($Family.PartialInspection.Fields -join ',' -cne 'Manifest,PackageKind,SignatureSha256') { throw 'Unexpected MSIX partial fields.' }
        $Family.Probe = { throw 'Partial inspection invoked the full probe.' }
        $Registry = New-InstallerFamilyRegistry -Plugin $Family
        $Runspaces = @(Get-Runspace).InstanceId
        $Local = Invoke-InstallerFamilyOperation -Registry $Registry -Family appx -Path $Fixture -Operation InspectPartial
        $Stream = New-WinGetHttpRangeStream -Uri $Uri -RecordRanges
        try {
          $Stream.Position = 7
          $Remote = Invoke-InstallerFamilyOperation -Registry $Registry -Family msix -Stream $Stream -Operation InspectPartial
          $Budget = Invoke-InstallerFamilyOperation -Registry $Registry -Family msix -Stream $Stream -Operation InspectPartial -Options @{ MaximumReadBytes = 1 }
          if ($Local.Applicability -cne 'indeterminate' -or $Remote.Applicability -cne 'indeterminate' -or
            $Local.Family -cne 'msix' -or $Remote.Family -cne 'msix') { throw 'The partial result asserted a family match.' }
          foreach ($Proof in $Local.Result, $Remote.Result) {
            if ($Proof.Status -cne 'Complete' -or $Proof.EvidenceScope -cne 'MSIXOuterMetadata' -or
              !$Proof.EvidenceOnly -or $Proof.WholeFileVerified) { throw "Wrong evidence envelope: $($Proof.Diagnostic)" }
          }
          if ($Local.Result.Metadata.Manifest.OuterXml -cne $Remote.Result.Metadata.Manifest.OuterXml -or
            $Local.Result.Metadata.SignatureSha256 -cne $Remote.Result.Metadata.SignatureSha256 -or
            !$Remote.Result.Metadata.SignatureSha256 -or $Local.Result.BytesRead -ne $Remote.Result.BytesRead) {
            throw 'Staged file and loopback metadata differed.'
          }
          if ($Budget.Applicability -cne 'indeterminate' -or $Budget.DiagnosticKind -cne 'Incomplete' -or
            $Budget.Result.Reason -cne 'LimitExceeded' -or $null -ne $Budget.Result.Metadata) { throw 'Incorrect budget failure.' }
          if ($Stream.Position -ne 7 -or !$Stream.CanRead -or !$Stream.CompletedRanges.Count -or $Stream.ResponseBytesRead -ge $Stream.Length) {
            throw 'The adapter lost stream ownership, position, or range locality.'
          }
          if ((Get-Command Get-MSIXPartialInfo -ErrorAction Ignore) -or (Get-Module -All -Name MSIX, PackageModule) -or
            (Compare-Object $Runspaces @(Get-Runspace).InstanceId)) { throw 'The adapter leaked parser state into the caller.' }
          @{
            Kind              = $Remote.Result.Metadata.PackageKind
            SignatureSha256   = $Remote.Result.Metadata.SignatureSha256
            BytesRead         = $Remote.Result.BytesRead
            ResponseBytesRead = $Stream.ResponseBytesRead
            Requests          = $Stream.RequestsUsed
          } | ConvertTo-Json -Compress
        } finally { $Stream.Dispose() }
      } -args $Stage, $Fixture, $Server.Uri.AbsoluteUri 2>&1
      $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
    } finally { Stop-MSIXHttpTestServer $Server }

    $Result = ($Output -join "`n") | ConvertFrom-Json
    $Result.Kind | Should -BeExactly 'Package'
    $Result.SignatureSha256 | Should -Match '^[0-9A-F]{64}$'
    $Result.BytesRead | Should -BeGreaterThan 0
    $Result.Requests | Should -BeGreaterThan 0
    $Server.Requests.ToArray().Status | Should -Not -Contain '200 OK'
  }
}
