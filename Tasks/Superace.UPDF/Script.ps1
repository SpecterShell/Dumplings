param($Context)

$ExportUPDF = Get-DumplingsTaskExport -From '#Superace.UPDF' -Key 'UPDF'

function Get-ReleaseNotes {
  param([Collections.IDictionary]$State)

  $ShortVersion = ($State.Version -split '\.')[0..2] -join '.'

  try {
    if (($null -ne $ExportUPDF) -and $ExportUPDF.Contains($ShortVersion)) {
      # ReleaseNotes (en-US)
      $State.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ExportUPDF.$ShortVersion.ReleaseNotes
      }
      # ReleaseNotes (zh-CN)
      $State.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = $ExportUPDF.$ShortVersion.ReleaseNotesCN
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) and ReleaseNotes (zh-CN) for version $($State.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

# Global
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://download.updf.com/updf/basic/win/updf-9000000000-win-full.exe'
}

# China
$Context.CurrentState.Installer += [ordered]@{
  InstallerLocale = 'zh-CN'
  InstallerUrl    = 'https://download.updf.cn/updf/basic/win/updf-8000000000-win-full.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator      = 'ETag'
  LegacyBaseline = @(
    @{
      Validator = 'ETag'
      Values    = @($Context.LastState['ETag'])
    }
    @{
      InstallerLocale = 'zh-CN'
      Validator       = 'ETag'
      Values          = @($Context.LastState['ETagCN'])
    }
  )
  ReadVersion    = {
    param($Path)
    $InstallerFileExtracted = New-TempFolder
    try {
      7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $Path 'UPDF.exe' | Out-Host
      [ordered]@{
        Version     = Join-Path $InstallerFileExtracted 'UPDF.exe' | Read-ProductVersionFromExe
        RealVersion = $Path | Read-ProductVersionFromExe
      }
    } finally {
      Remove-Item -LiteralPath $InstallerFileExtracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue
    }
  }
}
if ($Result.NeedsMetadata) {
  Get-ReleaseNotes -State $Result.CandidateState
}
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
