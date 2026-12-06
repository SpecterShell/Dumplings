#Requires -Version 7.4
# SPDX-License-Identifier: MIT

Describe 'Relocated Toolkit and Burn checkout sources' -Skip:(-not $IsWindows) {
  BeforeAll {
    $Repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
    . (Join-Path $Repo 'Modules/Dumplings.Plugins/Tests/Support/TestFixture.ps1')
    $Ids = 'Installer.Toolkit', 'Installer.Burn'
    Import-Module "$Repo/Core/Libraries/PluginStore.psm1" -ErrorAction Stop
    $Cold = Join-Path $TestDrive 'sparse checkout'
    $Checkout = Join-Path $Repo 'Modules/Dumplings.Plugins'
    $null = Export-DumplingsPluginStore -StorePath $Checkout -Plugin Installer.Burn -DestinationPath $Cold
    $Stages = @{}
    foreach ($Id in $Ids) {
      $Stages[$Id] = (Export-DumplingsPluginStore -StorePath $Cold -Plugin $Id -DestinationPath "$TestDrive/stage $Id").FullName
    }
    $Exported = (Export-DumplingsPluginStore -StorePath $Checkout -Plugin Installer.Burn -DestinationPath "$TestDrive/exported Burn").FullName
    Rename-Item -LiteralPath $Cold -NewName 'disconnected sources'
    $Disconnected = Join-Path $TestDrive 'disconnected sources'

    $Probe = Join-Path $TestDrive 'Invoke-BurnToolkitIsolationProof.ps1'
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Support/Invoke-BurnToolkitIsolationProof.ps1') -Destination $Probe
    $PowerShell = Join-Path $PSHOME 'pwsh.exe'
    $HostStage = $Stages['Installer.Toolkit']
    $StagedBurn = Join-Path $Stages['Installer.Burn'] 'Plugins/Installer.Burn'
  }

  It 'keeps Toolkit and Burn owner files unchanged through both exports' {
    Test-Path -LiteralPath $Cold | Should -BeFalse
    foreach ($Id in $Ids) {
      & "$PSScriptRoot/Support/Assert-StoreExport.ps1" -CheckoutStore $Disconnected -Stage $Stages[$Id] -Plugin $Id
    }
    & "$PSScriptRoot/Support/Assert-StoreExport.ps1" -CheckoutStore $Disconnected -Stage $Exported -Plugin Installer.Burn
  }

  It 'reports the missing declared owner without falling back to the old checkout location' {
    $Relative = 'Libraries/Infrastructure/Runtime.psm1'
    $Owner = Join-Path $Disconnected "Plugins/Installer.Toolkit/$Relative"
    $Old = Join-Path $Disconnected $Relative
    $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Old))
    Copy-Item -LiteralPath $Owner -Destination $Old
    Rename-Item -LiteralPath $Owner -NewName 'Runtime.psm1.offline'
    $Destination = Join-Path $TestDrive 'failed stage'
    try {
      { Export-DumplingsPluginStore -StorePath $Disconnected -DestinationPath $Destination -Plugin Installer.Toolkit } |
        Should -Throw -ExpectedMessage "*Plugin 'Installer.Toolkit' is missing '$Relative'*"
      Test-Path -LiteralPath $Destination | Should -BeFalse
    } finally {
      Rename-Item -LiteralPath "$Owner.offline" -NewName 'Runtime.psm1'
    }
  }

  It 'loads the standalone Toolkit managed sources and all four assemblies with no checkout module' {
    $Result = & $PowerShell -NoProfile -NonInteractive -File $Probe -ToolkitStage $HostStage
    $LASTEXITCODE | Should -Be 0
    $Result | Should -BeExactly 'ok'
  }

  It 'extracts the same real Burn payload from sparse-checkout and regular exports' {
    $Fixture = Resolve-DumplingsTestFixturePath (Resolve-DumplingsTestFixtureCatalogPath 'GrammarlyAddInSetup6.8.263.exe')
    if (!(Test-Path -LiteralPath $Fixture -PathType Leaf)) {
      Set-ItResult -Skipped -Because "Missing offline fixture: $Fixture"
      return
    }
    (Get-DumplingsTestFixtureHash -Path $Fixture) | Should -BeExactly 'DF9A7D7A30CB6D60D0C5EFC1AC052D664983F04C137A1BE43A477CD08660686C'
    $Evidence = foreach ($Module in $StagedBurn, (Join-Path $Exported 'Plugins/Installer.Burn')) {
      $Scratch = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
      $Output = & $PowerShell -NoProfile -NonInteractive -File $Probe -ToolkitStage $HostStage -BurnModule $Module -Fixture $Fixture -Scratch $Scratch
      $LASTEXITCODE | Should -Be 0
      $Output
    }
    $Evidence.Count | Should -Be 2
    $Evidence[0] | Should -BeExactly $Evidence[1]
    $Result = $Evidence[0] | ConvertFrom-Json
    $Result.InstallerType | Should -BeExactly 'burn'
    $Result.Name | Should -BeExactly 'GrammarlyInstaller_x64.msi'
    $Result.Length | Should -Be 675840
    $Result.Sha256 | Should -BeExactly '5FF0838DDB1E55ABC55108108F7D396865809AC6D042CB38C7F6EA1753646499'
  }
}
