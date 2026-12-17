param($Context)

function Get-ReleaseNotes {
  param([Collections.IDictionary]$State)
  try {
    $Object3 = Invoke-WebRequest -Uri 'https://hhdsoftware.com/serial-port-terminal/history' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object3.SelectSingleNode("//div[@class='p-vh-item' and contains(.//div[@class='p-vh-item-header-title'], '$($State.Version)')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $State.ReleaseTime = [datetime]::ParseExact(
        [regex]::Match($ReleaseNotesTitleNode.SelectSingleNode('.//div[@class="p-vh-item-header-title"]').InnerText, '(\d{1,2}/\d{1,2}/20\d{2})').Groups[1].Value,
        'M/dd/yyyy',
        $null
      ).ToString('yyyy-MM-dd')

      # ReleaseNotes (en-US)
      $State.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesTitleNode.SelectNodes('.//div[@class="p-vh-item-main-title"]/following-sibling::node()') | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseTime and ReleaseNotes (en-US) for version $($State.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = 'https://hhdsoftware.com/download/automated-serial-terminal.exe'
}

$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = 'https://hhdsoftware.com/download/automated-serial-terminal-arm64.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -AllowRollback -InstallerTracking @{
  Validator             = 'LastModified'
  SkipOlderLastModified = $true
  UserAgent             = $WinGetUserAgent
  LegacyBaseline        = @(
    @{
      Validator = 'LastModified'
      Values    = @($Context.LastState['LastModified'])
    }
    @{
      Architecture = 'arm64'
      Validator    = 'LastModified'
      Values       = @($Context.LastState['LastModifiedArm64'])
    }
  )
  ReadVersion           = {
    param($Path)
    $InstallerFileExtracted = New-TempFolder
    try {
      7z.exe e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $Path 'config.ini' | Out-Host
      $Object2 = Join-Path $InstallerFileExtracted 'config.ini' | Get-Item | Get-Content -Raw | ConvertFrom-Ini
      return "$($Object2.Configuration.MAJOR).$($Object2.Configuration.MINOR).$($Object2.Configuration.REVISION).$($Object2.Configuration.BUILD)"
    } finally {
      Remove-Item -LiteralPath $InstallerFileExtracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue
    }
  }
}
if ($Result.NeedsMetadata) { Get-ReleaseNotes -State $Result.CandidateState }
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
