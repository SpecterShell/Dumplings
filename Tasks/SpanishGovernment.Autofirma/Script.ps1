param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://administracionelectronica.gob.es/ctt/clienteafirma/descargas'

# EXE x86
$InstallerLink = $Object1.Links.Where({ try { $_.href.EndsWith('.zip') -and $_.href -match 'AutoFirma' -and -not $_.href.Contains('MSI') -and $_.href.Contains('32') } catch {} }, 'First')[0]
$VersionEXEx86 = [regex]::Match($InstallerLink.outerHTML, '(\d+(?:\.\d+)+)').Groups[1].Value
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x86'
  InstallerType        = 'zip'
  NestedInstallerType  = 'nullsoft'
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = "AutoFirma_32_v$($VersionEXEx86.Replace('.', '_'))_installer.exe"
    }
  )
  InstallerUrl         = $InstallerLink.href
}
# EXE x64
$InstallerLink = $Object1.Links.Where({ try { $_.href.EndsWith('.zip') -and $_.href -match 'AutoFirma' -and -not $_.href.Contains('MSI') -and $_.href.Contains('64') } catch {} }, 'First')[0]
$VersionEXEx64 = [regex]::Match($InstallerLink.outerHTML, '(\d+(?:\.\d+)+)').Groups[1].Value
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerType        = 'zip'
  NestedInstallerType  = 'nullsoft'
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = "AutoFirma_64_v$($VersionEXEx64.Replace('.', '_'))_installer.exe"
    }
  )
  InstallerUrl         = $InstallerLink.href
}
# MSI x86
$InstallerLink = $Object1.Links.Where({ try { $_.href.EndsWith('.zip') -and $_.href -match 'AutoFirma' -and $_.href.Contains('MSI') -and $_.href.Contains('32') } catch {} }, 'First')[0]
$VersionMSIx86 = [regex]::Match($InstallerLink.outerHTML, '(\d+(?:\.\d+)+)').Groups[1].Value
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x86'
  InstallerType        = 'zip'
  NestedInstallerType  = 'wix'
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = "AutoFirma_32_v$($VersionMSIx86.Replace('.', '_'))_installer.msi"
    }
  )
  InstallerUrl         = $InstallerLink.href
}
# MSI x64
$InstallerLink = $Object1.Links.Where({ try { $_.href.EndsWith('.zip') -and $_.href -match 'AutoFirma' -and $_.href.Contains('MSI') -and $_.href.Contains('64') } catch {} }, 'First')[0]
$VersionMSIx64 = [regex]::Match($InstallerLink.outerHTML, '(\d+(?:\.\d+)+)').Groups[1].Value
$Context.CurrentState.Installer += [ordered]@{
  Architecture         = 'x64'
  InstallerType        = 'zip'
  NestedInstallerType  = 'wix'
  NestedInstallerFiles = @(
    [ordered]@{
      RelativeFilePath = "AutoFirma_64_v$($VersionMSIx64.Replace('.', '_'))_installer.msi"
    }
  )
  InstallerUrl         = $InstallerLink.href
}

if (@(@($VersionEXEx86, $VersionEXEx64, $VersionMSIx86, $VersionMSIx64) | Sort-Object -Unique).Count -gt 1) {
  Write-DumplingsTaskLog -Context $Context -Level Error -Message "Inconsistent versions: EXE x86: ${VersionEXEx86}, EXE x64: ${VersionEXEx64}, MSI x86: ${VersionMSIx86}, MSI x64: ${VersionMSIx64}"
  return
}

# Version
$Context.CurrentState.Version = $VersionEXEx64

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    $Object2 = [System.IO.StreamReader]::new((Invoke-WebRequest -Uri 'https://administracionelectronica.gob.es/ctt/resources/Soluciones/138/Descargas/AF-whatsnew-ES.txt').RawContentStream)

    while (-not $Object2.EndOfStream) {
      $String = $Object2.ReadLine()
      if ($String -match "^AutoFirma v$([regex]::Escape($Context.CurrentState.Version))") {
        $null = $Object2.ReadLine()
        break
      }
    }
    if (-not $Object2.EndOfStream) {
      $ReleaseNotesObjects = [System.Collections.Generic.List[string]]::new()
      while (-not $Object2.EndOfStream) {
        $String = $Object2.ReadLine()
        if ($String -notmatch '^AutoFirma v\d+(\.\d+)+') {
          $ReleaseNotesObjects.Add($String)
        } else {
          break
        }
      }
      # ReleaseNotes (es-ES)
      $Context.CurrentState.Locale += [ordered]@{
        Locale = 'es-ES'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesObjects | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (es-ES) for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
