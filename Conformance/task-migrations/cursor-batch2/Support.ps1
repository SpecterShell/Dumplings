# SPDX-License-Identifier: MIT

function Enter-CursorReplayScope ([string]$Root) {
  Import-Module PowerHTML, powershell-yaml -ErrorAction Stop
  Import-Module "$Root/Core/Libraries/Logging.psm1" -Global
  . "$Root/Utilities/Testing/Import-DumplingsTestPlugins.ps1" -Plugin Task.Package, Content.Html, Content.Format, Source.GitHubRelease
  $module = (Get-Command Send-WinGetManifest -ErrorAction Stop).Module
  $login = & $module { $Script:GitHubTokenUsername; $Script:GitHubTokenUsername = $null }
  $names = 'DumplingsCache', 'DumplingsStorage', 'DumplingsOutput', 'DumplingsPreference'
  $saved = @{}
  foreach ($name in $names) {
    $var = Get-Variable -Name $name -Scope Global -ErrorAction Ignore
    if ($var) { $saved[$name] = $var.Value }
  }
  @{ Module = $module; Login = $login; Globals = $names; Saved = $saved }
}

function Exit-CursorReplayScope ($Scope) {
  & $Scope.Module { param ($Login) $Script:GitHubTokenUsername = $Login } $Scope.Login
  foreach ($name in $Scope.Globals) {
    if ($Scope.Saved.ContainsKey($name)) { Set-Variable -Name $name -Scope Global -Value $Scope.Saved[$name] }
    else { Remove-Variable -Name $name -Scope Global -ErrorAction Ignore }
  }
}

function New-CursorReplayDirectory ($Root, $Repo, $Name) {
  $dir = [IO.Directory]::CreateDirectory((Join-Path $Root ([guid]::NewGuid()))).FullName
  Copy-Item -LiteralPath "$Repo/Tasks/$Name/Config.yaml", "$Repo/Tasks/$Name/Script.ps1" -Destination $dir
  $dir
}

function New-CursorDryPreference ($Directory, [switch]$Force) {
  $Global:DumplingsOutput = "$Directory/Outputs"
  $Global:DumplingsCache = [IO.Directory]::CreateDirectory("$Directory/cache").FullName
  $Global:DumplingsStorage = [hashtable]::Synchronized(@{
      __DumplingsWinGetSubmissionClaims = [Collections.Concurrent.ConcurrentDictionary[string, string]]::new([StringComparer]::OrdinalIgnoreCase)
    })
  $preference = @{
    Dry = $true; EnableSubmit = $true; EnableWrite = $false; EnableMessage = $false
    SkipInstallerAnalysis = $true; WinGetOriginRepoOwner = 'offline'; LocalRepoPath = "$Directory/repo"
  }
  if ($Force) { $preference.Force = $true }
  $preference
}

function Add-CursorReference ($Directory, $Package, $Version, [hashtable[]]$Variants, [switch]$ChineseLocale) {
  $leaf = Get-WinGetLocalPackagePath -PackageIdentifier $Package -PackageVersion $Version -RootPath "$Directory/repo/manifests"
  $null = [IO.Directory]::CreateDirectory($leaf)
  $identity = @{ PackageIdentifier = $Package; PackageVersion = $Version; ManifestVersion = '1.12.0' }
  $installers = @(foreach ($variant in $Variants) {
      $variant + @{ Architecture = 'x64'; InstallerUrl = 'https://example.invalid/previous.exe'; InstallerSha256 = 'a' * 64 }
    })
  ($identity + @{ ManifestType = 'version'; DefaultLocale = 'en-US' }) | ConvertTo-Yaml -OutFile "$leaf/$Package.yaml"
  ($identity + @{ ManifestType = 'installer'; Installers = $installers }) | ConvertTo-Yaml -OutFile "$leaf/$Package.installer.yaml"
  ($identity + @{ ManifestType = 'defaultLocale'; PackageLocale = 'en-US'; Publisher = 'Example'; PackageName = 'Offline fixture'; License = 'MIT'; ShortDescription = 'Offline fixture.' }) |
    ConvertTo-Yaml -OutFile "$leaf/$Package.locale.en-US.yaml"
  if ($ChineseLocale) {
    ($identity + @{ ManifestType = 'locale'; PackageLocale = 'zh-CN' }) | ConvertTo-Yaml -OutFile "$leaf/$Package.locale.zh-CN.yaml"
  }
}

function Invoke-CursorFixtureTask ($Directory, $Name) {
  $task = New-DumplingsPackageTaskContext -Properties @{ Path = $Directory; Name = $Name }
  try { & $task.ScriptPath -Context $task; $task }
  finally { $task.ArtifactOwner.Dispose() }
}

function Get-CursorReplayFiles ($Directory) {
  Get-ChildItem -LiteralPath $Directory -Filter '*.yaml' | Get-FileHash | Sort-Object Path
}

function Read-CursorManifest ($Directory, $Package, $Version) {
  Read-WinGetLocalManifests -PackageIdentifier $Package -Path "$Directory/Outputs/WinGet/$Package/$Version" | ConvertFrom-WinGetManifestYaml
}
