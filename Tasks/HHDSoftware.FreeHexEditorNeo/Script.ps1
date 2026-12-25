param($Context)

function Get-ReleaseNotes {
  param([Collections.IDictionary]$State)
  try {
    $Object2 = Invoke-WebRequest -Uri 'https://hhdsoftware.com/free-hex-editor/history' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object2.SelectSingleNode("//div[@class='p-vh-item' and contains(.//div[@class='p-vh-item-header-title'], '$($State.Version)')]")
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
  InstallerUrl = 'https://hhdsoftware.com/download/free-hex-editor-neo.exe'
}

$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = 'https://hhdsoftware.com/download/free-hex-editor-neo-arm64.exe'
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
    $Version = Read-ProductVersionFromExe -Path $Path
    if (-not [string]::IsNullOrWhiteSpace($Version)) { return $Version }
    $SevenZipCmd = $null
    foreach ($Name in $(if ($IsWindows) { @('7z.exe', '7z') } else { @('7zz', '7z', '7z.exe') })) {
      $SevenZipCmd = Get-Command -Name $Name -ErrorAction SilentlyContinue | Select-Object -First 1
      if ($SevenZipCmd) { break }
    }
    if (-not $SevenZipCmd) { throw "No 7-Zip command was found to extract config.xml from '$Path'." }
    $InstallerFileExtracted = New-TempFolder
    try {
      & $SevenZipCmd e -aoa -ba -bd -y -o"${InstallerFileExtracted}" $Path 'config.xml' | Out-Null
      if ($SevenZipCmd.CommandType -eq 'Application' -and $LASTEXITCODE -ne 0) {
        throw "Failed to extract config.xml from '$Path' (exit code $LASTEXITCODE)."
      }
      $ConfigPath = Join-Path $InstallerFileExtracted 'config.xml'
      if (-not (Test-Path -LiteralPath $ConfigPath -PathType Leaf)) {
        throw "config.xml was not extracted from '$Path'."
      }
      $Config = ([xml](Get-Content -LiteralPath $ConfigPath -Raw)).Setup.Configuration
      $Parts = foreach ($Field in 'MAJOR', 'MINOR', 'REVISION', 'BUILD') {
        $Raw = $Config.$Field
        if ($Raw -isnot [string] -or $Raw.Trim() -cnotmatch '^\d+$') {
          throw "config.xml in '$Path' has an invalid or missing '$Field' version field."
        }
        $Raw.Trim()
      }
      return ($Parts -join '.')
    } finally {
      Remove-Item -LiteralPath $InstallerFileExtracted -Recurse -Force -ErrorAction Continue -ProgressAction SilentlyContinue
    }
  }
}
if ($Result.NeedsMetadata) { Get-ReleaseNotes -State $Result.CandidateState }
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
