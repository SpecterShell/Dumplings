# SPDX-License-Identifier: Apache-2.0
#Requires -Version 7.6

BeforeAll {
  $Script:RepoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
  $Script:Validator = Join-Path $PSScriptRoot 'Test-TaskScriptLazyImports.ps1'
}

Describe 'Test-TaskScriptLazyImports validator' -Tag 'Unit' {
  It 'accepts valid top-level, conditional, multi-ID, and callback imports' {
    $Good1 = Join-Path $TestDrive 'good-toplevel.ps1'
    Set-Content -LiteralPath $Good1 @'
param($Context)
Import-DumplingsPlugin 'Browser.Playwright'
Use-PlaywrightPage -Uri 'https://example.test' -ScriptBlock {
  param($Page)
  Get-PlaywrightText -Page $Page
}
'@
    $Good2 = Join-Path $TestDrive 'good-conditional-and-callback.ps1'
    Set-Content -LiteralPath $Good2 @'
param($Context)
$Update = Get-DumplingsTaskUpdate -Context $Context -InstallerTracking @{
  Validator   = 'ETag'
  ReadVersion = { param($Path) Import-DumplingsPlugin 'Installer.MSI'; Read-ProductVersionFromMsi -Path $Path }
}
if ($Update.NeedsMetadata) {
  Import-DumplingsPlugin 'Installer.MSI', 'Installer.NSIS'
  $null = read-productversionfrommsi -Path 'a.msi'
  $null = Get-NSISInfo -Path 'b.exe'
}
'@
    $Hits = @(& $Script:Validator -RepositoryRoot $Script:RepoRoot -Path @($Good1, $Good2))
    $Hits | Should -BeNullOrEmpty
  }

  It 'rejects missing imports, sibling-branch imports, && chained imports, dynamic IDs, and mis-cased plugin IDs' {
    $BadMissing = Join-Path $TestDrive 'bad-missing.ps1'
    Set-Content -LiteralPath $BadMissing @'
param($Context)
$null = Read-ProductVersionFromMsi -Path 'a.msi'
'@
    $BadSibling = Join-Path $TestDrive 'bad-sibling.ps1'
    Set-Content -LiteralPath $BadSibling @'
param($Context)
if ($true) {
  Import-DumplingsPlugin 'Installer.MSI'
}
$null = Read-ProductVersionFromMsi -Path 'a.msi'
'@
    $BadChain = Join-Path $TestDrive 'bad-chain.ps1'
    Set-Content -LiteralPath $BadChain @'
param($Context)
$true && Import-DumplingsPlugin 'Installer.MSI'
$null = Read-ProductVersionFromMsi -Path 'a.msi'
'@
    $BadDyn = Join-Path $TestDrive 'bad-dynamic.ps1'
    Set-Content -LiteralPath $BadDyn @'
param($Context)
$Id = 'Installer.MSI'
Import-DumplingsPlugin $Id
$null = Read-ProductVersionFromMsi -Path 'a.msi'
'@
    $BadCase = Join-Path $TestDrive 'bad-case.ps1'
    Set-Content -LiteralPath $BadCase @'
param($Context)
Import-DumplingsPlugin 'installer.msi'
$null = Read-ProductVersionFromMsi -Path 'a.msi'
'@
    $BadBackground = Join-Path $TestDrive 'bad-background.ps1'
    Set-Content -LiteralPath $BadBackground @'
param($Context)
Import-DumplingsPlugin 'Installer.MSI' &
$null = Read-ProductVersionFromMsi -Path 'a.msi'
'@
    $BadParallel = Join-Path $TestDrive 'bad-parallel.ps1'
    Set-Content -LiteralPath $BadParallel @'
param($Context)
Import-DumplingsPlugin 'Installer.MSI'
1 | ForEach-Object -Parallel { Read-ProductVersionFromMsi -Path 'a.msi' }
'@
    $BadDupId = Join-Path $TestDrive 'bad-dupid.ps1'
    Set-Content -LiteralPath $BadDupId @'
param($Context)
Import-DumplingsPlugin -Id 'Browser.Playwright' -Id 'Installer.MSI'
$null = Read-ProductVersionFromMsi -Path 'a.msi'
'@

    (@(& $Script:Validator -RepositoryRoot $Script:RepoRoot -Path @($BadMissing)).Kind) | Should -Contain 'MissingLazyImport'
    (@(& $Script:Validator -RepositoryRoot $Script:RepoRoot -Path @($BadSibling)).Kind) | Should -Contain 'MissingLazyImport'
    (@(& $Script:Validator -RepositoryRoot $Script:RepoRoot -Path @($BadChain)).Kind) | Should -Contain 'MissingLazyImport'
    (@(& $Script:Validator -RepositoryRoot $Script:RepoRoot -Path @($BadDyn)).Kind) | Should -Contain 'DynamicImport'
    (@(& $Script:Validator -RepositoryRoot $Script:RepoRoot -Path @($BadCase)).Kind) | Should -Contain 'UnknownPluginId'
    (@(& $Script:Validator -RepositoryRoot $Script:RepoRoot -Path @($BadCase)).Kind) | Should -Contain 'MissingLazyImport'
    (@(& $Script:Validator -RepositoryRoot $Script:RepoRoot -Path @($BadBackground)).Kind) | Should -Contain 'MissingLazyImport'
    (@(& $Script:Validator -RepositoryRoot $Script:RepoRoot -Path @($BadParallel)).Kind) | Should -Contain 'MissingLazyImport'
    (@(& $Script:Validator -RepositoryRoot $Script:RepoRoot -Path @($BadDupId)).Kind) | Should -Contain 'DynamicImport'
    (@(& $Script:Validator -RepositoryRoot $Script:RepoRoot -Path @($BadDupId)).Kind) | Should -Contain 'MissingLazyImport'
  }
}
