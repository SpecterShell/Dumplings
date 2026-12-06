#Requires -Version 7.4

function Get-InstallerProfileRoutes {
  param ([string]$Repository)

  $Plugins = Join-Path $Repository 'Modules/Dumplings.Plugins/Plugins'
  foreach ($Directory in Get-ChildItem -LiteralPath $Plugins -Directory -Filter 'Installer.*') {
    $Manifest = Join-Path $Directory.FullName "$($Directory.Name).psd1"
    if (!(Test-Path -LiteralPath $Manifest -PathType Leaf)) { continue }
    $Spec = (Import-PowerShellDataFile -LiteralPath $Manifest).PrivateData.DumplingsInstallerPlugin
    if (!$Spec) { continue }
    [pscustomobject]@{
      Family         = $Directory.Name -replace '^Installer\.', '' -replace '\.InProcess$', ''
      Plugin = $Directory.Name; RegisteredId = $Spec.Id
      ManifestSource = [IO.Path]::GetRelativePath($Repository, $Manifest)
      Kind           = 'NativeDescriptor'
      Recipe         = Join-Path $Directory.FullName 'Plugin.psd1'
      Issue          = $null
    }
  }
}

function Write-InstallerProfileJson {
  param ($Value, [string]$Path, [int]$Depth = 14)

  ConvertTo-Json -InputObject $Value -Depth $Depth -WarningAction Stop |
    Set-Content -LiteralPath $Path -Encoding utf8NoBOM -ErrorAction Stop
}

function Get-InstallerProfileCpu {
  $Samples = @{}
  foreach ($Process in (Get-Process -Name pwsh, dotnet -ErrorAction Ignore)) {
    if ($Process.Id -eq $PID) { continue }
    try {
      $Time = $Process.CPU
      if ($null -ne $Time) { $Samples[$Process.Id] = $Time }
    } catch [InvalidOperationException] {
      # A peer can exit between enumeration and reading its CPU time.
    } finally { $Process.Dispose() }
  }
  return $Samples
}
