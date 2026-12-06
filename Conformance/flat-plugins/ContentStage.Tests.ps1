#Requires -Version 7.4

Describe 'Flat content plugins' -Tag Unit {
  BeforeAll {
    $Root = (Resolve-Path "$PSScriptRoot/../..").Path
    $Build = Join-Path $Root 'Utilities/Testing/New-DumplingsPluginStage.ps1'
  }

  It 'stages <Id> independently and uses its public API from a clean process' -ForEach @(
    @{ Id = 'Content.Text' }
    @{ Id = 'Content.Html' }
  ) {
    $Stage = & $Build -Destination (Join-Path $TestDrive $Id) -Plugin $Id
    $Output = pwsh -NoProfile -NonInteractive -Command {
      param ($StageRoot, $Id)
      $ErrorActionPreference = 'Stop'
      Set-Location ([IO.Path]::GetTempPath())
      & "$StageRoot/Import-Plugins.ps1"
      $PSModuleAutoLoadingPreference = 'None'

      if ($Id -eq 'Content.Text') {
        $Stream = [IO.MemoryStream]::new([Text.Encoding]::UTF8.GetBytes('skip:hello'))
        try {
          $Stream.Position = 5
          $Result = Read-BoundedTextStream -Stream $Stream -MaximumBytes 5
          if ($Result -cne 'hello' -or $Stream.Position -ne 5) { throw 'Bounded reading did not preserve the stream position.' }
        } finally {
          $Stream.Dispose()
        }
        foreach ($Name in 'BinaryIO', 'PatternSearch', 'PEImageReader') {
          if (-not ([Management.Automation.PSTypeName]"Dumplings.InstallerInfrastructure.$Name").Type) {
            throw "Missing shared managed type $Name after the first compile."
          }
        }
        if (([Management.Automation.PSTypeName]'Dumplings.InstallerInfrastructure.InstallShieldDecodedStream').Type -or
          (Test-Path -LiteralPath "$StageRoot/Plugins/$Id/Source/Managed/InstallerInfrastructure/InstallShieldTransform.cs")) {
          throw 'The text plugin shipped or loaded an InstallShield transform.'
        }
        foreach ($Name in 'Import-InstallerInfrastructure', 'New-BoundedReadStream') {
          $Command = Get-Command $Name -ListImported -ErrorAction Stop
          if ($Command.Module.Path -notlike "$StageRoot*Plugins*Installer.Toolkit*") { throw "$Name did not come from its shared owner." }
        }
        if (Get-Command ConvertFrom-Html -ErrorAction Ignore) {
          throw 'The text plugin loaded the unrelated HTML owner.'
        }
      } else {
        $Result = '**offline** &amp; local' | Convert-MarkdownToHtml | Get-TextContent
        if ($Result -cne 'offline & local') { throw "Unexpected projected text: $Result" }
        if ((Get-Command ConvertFrom-Html).Version -ne [version]'0.2.0') { throw 'The pinned PowerHTML version was not loaded.' }
        if (Get-Command ConvertTo-MarkdownEscapedText -ErrorAction Ignore) {
          throw 'The HTML plugin imported the unrelated text plugin.'
        }
      }
      if (Get-Module -All -Name PackageModule, InstallerParsers, Messaging, MessageQueue) { throw 'An unrelated module loaded.' }
      'Standalone content verified'
    } -args $Stage.FullName, $Id
    $LASTEXITCODE | Should -Be 0
    $Output | Should -Contain 'Standalone content verified'
  }
}
