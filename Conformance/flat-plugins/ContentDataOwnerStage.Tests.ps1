#Requires -Version 7.4
# SPDX-License-Identifier: MIT

param([string]$BaselineStage)

Describe 'Content and Data owner store parity' -Tag Offline {
  BeforeAll {
    $Repo = (Resolve-Path -LiteralPath "$PSScriptRoot/../..").ProviderPath
    $Ids = @(
      'Content.ElectronBuilderFeed', 'Content.Format', 'Content.Html', 'Content.Text',
      'Data.Conversion', 'Data.Object', 'Data.ProtocolBuffers', 'Data.Versioning', 'Data.YamlSchema'
    )
    $Stage = & "$Repo/Utilities/Testing/New-DumplingsPluginStage.ps1" -Plugin $Ids -IncludeCore -Destination "$TestDrive/assembled content and data"
    $Relocated = Join-Path $TestDrive 'relocated content and data'
    Move-Item -LiteralPath $Stage.FullName -Destination $Relocated
    Import-Module "$Relocated/PluginLayout.psm1"
    $Layout = Read-DumplingsPluginStore -Path $Relocated

    function Read-StaticOutput ([string]$StageRoot) {
      $Output = & (Join-Path $PSHOME ($IsWindows ? 'pwsh.exe' : 'pwsh')) -NoProfile -NonInteractive -Command {
        param($StageRoot, $Repo, $PluginIds)
        $ErrorActionPreference = 'Stop'
        $WarningPreference = 'SilentlyContinue'
        Set-Location ([IO.Path]::GetTempPath())
        if ($StageRoot) {
          $null = & "$StageRoot/Import-Plugins.ps1"
          if (Get-Module -All -Name PackageModule, TaskUpdate, WinGetSubmission) { throw 'The data stage loaded an unrelated module.' }
        } else { . "$Repo/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin ($PluginIds.Split(',')) }

        $Stream = [IO.MemoryStream]::new([Text.Encoding]::UTF8.GetBytes('skip:hello'))
        try {
          $Stream.Position = 5
          $Text = Read-BoundedTextStream -Stream $Stream -MaximumBytes 5
          if ($Stream.Position -ne 5) { throw 'Bounded reading changed the stream position.' }
        } finally { $Stream.Dispose() }

        $Yaml = Get-Content -LiteralPath "$Repo/Conformance/flat-plugins/Source.ElectronBuilder/Fixtures/latest.yml" -Raw
        $Schema = @{ type = 'object'; required = @('Version'); properties = @{ Version = @{ type = 'string' } } }
        [ordered]@{
          ElectronBuilder = ConvertFrom-ElectronBuilderUpdateFeed -Content $Yaml
          Format          = '-First &amp; second;' | Format-Text
          Html            = '**offline** &amp; local' | Convert-MarkdownToHtml | Get-TextContent
          Text            = $Text
          Conversion      = Copy-Object ([ordered]@{ A = @(@{ X = 1 }); B = @() })
          Object          = ConvertFrom-Ini -Content "[Product]`nVersion=2.10"
          ProtocolBuffers = ConvertFrom-ProtoBuf -Content ([byte[]](0x08, 42, 0x12, 2, 65, 66))
          Versioning      = ([ChunkVersion]'2.10').CompareTo([ChunkVersion]'2.9')
          YamlSchema      = @(
            Test-YamlObject -InputObject @{ Version = '2.10' } -Schema $Schema
            Test-YamlObject -InputObject @{ Version = 210 } -Schema $Schema
          )
        } | ConvertTo-Json -Depth 16 -Compress -WarningAction Stop
      } -args $StageRoot, $Repo, ($Ids -join ',') 2>&1
      $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
      $Output -join "`n"
    }
  }

  It 'exports the nine owners and the Toolkit dependency without copying shared commands into them' {
    & "$PSScriptRoot/Support/Assert-StoreExport.ps1" -CheckoutStore "$Repo/Modules/Dumplings.Plugins" -Stage $Relocated -Plugin $Ids
    $Layout.Plugins['Data.Object'].Requires | Should -BeExactly 'Content.Text'
    $Layout.Plugins['Data.YamlSchema'].Requires | Should -BeExactly 'Data.Conversion'
    $Layout.Order | Should -Contain 'Installer.Toolkit'
    Test-Path -LiteralPath "$Relocated/Plugins/Data.YamlSchema/Libraries/Data/Conversion.psm1" | Should -BeFalse
  }

  It 'matches the checkout and, if supplied, the trusted before stage for all nine static outputs' {
    $Actual = Read-StaticOutput $Relocated
    [Text.Json.Nodes.JsonNode]::DeepEquals([Text.Json.Nodes.JsonNode]::Parse($Actual),
      [Text.Json.Nodes.JsonNode]::Parse((Read-StaticOutput ''))) | Should -BeTrue
    if ($BaselineStage) {
      [Text.Json.Nodes.JsonNode]::DeepEquals([Text.Json.Nodes.JsonNode]::Parse($Actual),
        [Text.Json.Nodes.JsonNode]::Parse((Read-StaticOutput $BaselineStage))) | Should -BeTrue
    }
    ($Actual | ConvertFrom-Json).YamlSchema | Should -Be @($true, $false)
  }

  It 'binds every declared command from its relocated owner' {
    $Output = & (Join-Path $PSHOME ($IsWindows ? 'pwsh.exe' : 'pwsh')) -NoProfile -NonInteractive -Command {
      param($StageRoot, $OwnerIds)
      $ErrorActionPreference = 'Stop'
      $WarningPreference = 'SilentlyContinue'
      Import-Module "$StageRoot/PluginLayout.psm1"
      $null = & "$StageRoot/Import-Plugins.ps1" -Runtime
      $Plugins = @(foreach ($Id in $OwnerIds.Split(',')) {
          New-DumplingsPluginServiceDefinition -Path $StageRoot -Plugin $Id
        })
      $Runtime = Start-DumplingsPluginRuntime -Plugin $Plugins
      $Count = 0
      try {
        foreach ($Id in $Plugins.Id) {
          $Commands = $Runtime.Registry.Resolve($Id, $Id)
          $Count += $Commands.Count
          if (!$Commands.Count) { throw "No command binding for '$Id'." }
          foreach ($Command in $Commands.Values) {
            $Match = @(Get-Command -Name $Command.Name -All -ListImported)
            if ($Match.Count -ne 1 -or $Match[0].Module.Path -cne $Command.Module.Path) { throw "Shadowed command: $($Command.Name)" }
          }
        }
        [ordered]@{ Services = $Plugins.Count; Commands = $Count } |
          ConvertTo-Json -Compress
      } finally { $Runtime.Dispose() }
    } -args $Relocated, (($Ids | Where-Object { $_ -ne 'Data.Versioning' }) -join ',') 2>&1
    $LASTEXITCODE | Should -Be 0 -Because ($Output -join "`n")
    $Result = $Output | ConvertFrom-Json
    $Result.Services | Should -Be 8
    $Result.Commands | Should -Be 33
  }
}
