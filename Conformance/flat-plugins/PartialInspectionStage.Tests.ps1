#Requires -Version 7.4
# SPDX-License-Identifier: MIT

Describe 'Relocated partial installer CLI' {
  BeforeAll {
    $Root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
    . (Join-Path $Root 'Modules/Dumplings.Plugins/Tests/Support/MsiTableDataFixture.ps1')
    . (Join-Path $Root 'Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1')
    $Built = & (Join-Path $Root 'Utilities/Testing/New-DumplingsPluginStage.ps1') -Destination (Join-Path $TestDrive 'original') -Plugin Installer.Toolkit, Installer.MSI.InProcess
    $Stage = Join-Path $TestDrive 'relocated'
    Move-Item -LiteralPath $Built.FullName -Destination $Stage
    Copy-Item (Join-Path $Root 'Toolkits/installer/Invoke-DumplingsInstaller.ps1') $Stage
    $Cli = Join-Path $Stage 'Invoke-DumplingsInstaller.ps1'
    $Fixture = Join-Path $TestDrive 'synthetic.msi'
    [IO.File]::WriteAllBytes($Fixture, (New-TestMsiPropertyMember).Bytes)
    $Pwsh = Join-Path $PSHOME ($IsWindows ? 'pwsh.exe' : 'pwsh')
  }

  It 'lists partial evidence fields independently of full operations' {
    $Text = & $Pwsh -NoProfile -NonInteractive -WorkingDirectory $TestDrive -File $Cli -Plugin Installer.MSI.InProcess
    $LASTEXITCODE | Should -Be 0
    $Result = $Text | ConvertFrom-Json
    $Result.Families.Id | Should -BeExactly @('chromium-setup', 'installshield', 'msi')
    $Msi = $Result.Families | Where-Object Id -CEQ 'msi'
    $Msi.Operations | Should -Contain 'InspectPartial'
    $Msi.Operations | Should -Contain 'Expand'
    $Msi.PartialFields | Should -BeExactly @('Properties', 'SummaryInformation')
  }

  It 'returns successful partial JSON without classifying it as a probed match' {
    $Text = & $Pwsh -NoProfile -NonInteractive -WorkingDirectory $TestDrive -File $Cli -Plugin Installer.MSI.InProcess -Operation InspectPartial -Family wix -Path $Fixture
    $LASTEXITCODE | Should -Be 0
    $Result = $Text | ConvertFrom-Json
    $Result.Applicability | Should -BeExactly 'indeterminate'
    $Result.Result.Status | Should -BeExactly 'Complete'
    $Result.Result.Metadata.Properties.ProductName | Should -BeExactly 'Portable fixture'
    $Result.Result.WholeFileVerified | Should -BeFalse
  }

  It 'returns an incomplete evidence exit code when the read budget is exhausted' {
    $Text = & $Pwsh -NoProfile -NonInteractive -WorkingDirectory $TestDrive -File $Cli -Plugin Installer.MSI.InProcess -Operation InspectPartial -Family msi -Path $Fixture -OptionsJson '{"MaximumReadBytes":512}'
    $LASTEXITCODE | Should -Be 2
    $Result = $Text | ConvertFrom-Json
    $Result.Result.Status | Should -BeExactly 'Incomplete'
    $Result.Result.Reason | Should -BeExactly 'LimitExceeded'
    $Result.Result.Metadata | Should -BeNullOrEmpty
  }

  It 'expands the pinned ScreenToGif MSI payload without running it' -Tag RealFixture {
    $Path = Resolve-DumplingsTestFixturePath (Resolve-DumplingsTestFixtureCatalogPath 'ScreenToGif-2.43.2-x64.msi')
    if (!(Test-Path -LiteralPath $Path -PathType Leaf)) { Set-ItResult -Skipped -Because "Missing offline MSI fixture: $Path"; return }
    $Hash = '37AA0A58DAEAFBB068ED5039D93892399A25568610B63B7D1E6C3F007D10B8CC'
    (Get-FileHash -LiteralPath $Path).Hash | Should -BeExactly $Hash
    $Destination = Join-Path $TestDrive 'expanded MSI'
    $Options = @{ DestinationPath = $Destination; Name = 'ScreenToGif.exe'; CollisionAction = 'Error'; MaximumExpandedBytes = 64MB } | ConvertTo-Json -Compress
    $Text = & $Pwsh -NoProfile -NonInteractive -WorkingDirectory $TestDrive -File $Cli -Plugin Installer.MSI.InProcess -Operation Expand -Family msi -Path $Path -OptionsJson $Options 2>&1
    $LASTEXITCODE | Should -Be 0 -Because ($Text -join "`n")
    $Result = $Text | ConvertFrom-Json
    $Expected = Join-Path $Destination 'ProgramFiles64Folder/ScreenToGif/ScreenToGif.exe'
    $Result.Result | Should -BeExactly @($Expected)
    (Get-FileHash -LiteralPath $Expected).Hash | Should -BeExactly '70998FA106E48AE83912353F1C40E839939FDB77B4DAFCCEEEDB321FCAEBDDB7'
    (Get-FileHash -LiteralPath $Path).Hash | Should -BeExactly $Hash
  }
}
