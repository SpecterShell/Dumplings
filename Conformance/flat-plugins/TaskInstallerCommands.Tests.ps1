#Requires -Version 7.4

Describe 'Staged command availability for existing tasks' -Tag Unit {
  It 'resolves commands used in task scripts and preserves native parser pipeline input' {
    $root = (Resolve-Path "$PSScriptRoot/../..").Path
    $plugins = 'Task.Package', 'Task.Simple', 'Source.GitHubRelease', 'Content.Html', 'Content.Format', 'Browser.Playwright', 'Browser.WebDriver', 'Data.ProtocolBuffers'
    $stage = & "$root/Utilities/Testing/New-DumplingsPluginStage.ps1" -Destination "$TestDrive/task runtime" -Plugin $plugins
    $rows = Get-Content "$root/Utilities/Testing/Data/inventory/task-consumers.jsonl" | ConvertFrom-Json -AsHashtable
    $names = @($rows | ForEach-Object { $_['commands'] } | Where-Object { $_ } | Sort-Object -Unique) -join ','
    $probe = {
      param($entry, $names, $flat, $selection)
      $ErrorActionPreference = 'Stop'
      if ($flat -eq 'yes') { $null = & $entry } else { . $entry -Plugin ($selection.Split(',')) }
      $feed = 'version: 2.3.4'
      foreach ($name in 'ConvertFrom-ElectronBuilderUpdateFeed', 'ConvertFrom-ElectronBuilderLatestYaml') {
        if ((Get-Command $name).ModuleName -cne 'ElectronBuilderFeed') { throw "$name has the wrong command owner." }
        if (($feed | & $name).Version -ne '2.3.4') { throw "$name lost feed pipeline input." }
      }
      if ($flat -eq 'yes') {
        if (Get-Module -All -Name PackageModule) { throw 'Loaded the umbrella while opening the stage.' }
        $release = ('A' * 40 + ' Example-1.2.3-full.nupkg 123') | ConvertFrom-SquirrelReleases
        if ($release.Version -ne '1.2.3') { throw 'The Squirrel feed reader lost pipeline input.' }
        $app = '<AppInstaller Version="1.2.3.4"><MainPackage Uri="https://example.invalid/Tool.msix"/></AppInstaller>' | Get-AppInstallerInfo
        if ($app.InstallerUrl -cne 'https://example.invalid/Tool.msix') { throw 'The MSIX reader did not resolve its package.' }
      }
      $available = (Get-Command -CommandType Function, Alias -ListImported).Name
      $names.Split(',') | Where-Object { $_ -in $available }
    }
    $expected = @(pwsh -NoProfile -NonInteractive -Command $probe -args "$root/Utilities/Testing/Import-DumplingsTestPlugins.ps1", $names, 'no', ($plugins -join ','))
    $LASTEXITCODE | Should -Be 0
    $actual = @(pwsh -NoProfile -NonInteractive -Command $probe -args "$($stage.FullName)/Import-Plugins.ps1", $names, 'yes')
    $LASTEXITCODE | Should -Be 0
    $expected | Should -Contain 'ConvertFrom-SquirrelReleases'
    @($expected | Where-Object { $_ -notin $actual }) | Should -BeNullOrEmpty
  }
}
