param($Context)

function Get-ReleaseNote {
  param([Collections.IDictionary]$State)
  try {
    $Object4 = Invoke-WebRequest -Uri 'https://www.untis.at/fileadmin/downloads/2027/releasenotes.html' | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object4.SelectSingleNode("//h2[contains(., '$($State.Version.Split('.')[0..2] -join '.')')]")
    if ($ReleaseNotesTitleNode) {
      # ReleaseTime
      $State.ReleaseTime = [datetime]::ParseExact([regex]::Match($ReleaseNotesTitleNode.InnerText, '(\d{1,2}\.\d{1,2}\.20\d{2})').Groups[1].Value, [string[]]@('dd.MM.yyyy', 'd.M.yyyy'), $null).ToString('yyyy-MM-dd')

      # ReleaseNotes (de-AT)
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
      $State.Locale += [ordered]@{
        Locale = 'de-AT'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (de-AT) for version $($State.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}

# x86
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x86'
  InstallerType = 'nullsoft'
  InstallerUrl  = 'https://www.untis.at/fileadmin/downloads/2027/SetupUntis2027.exe'
}

# x64
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'nullsoft'
  InstallerUrl  = 'https://www.untis.at/fileadmin/downloads/2027/SetupUntis2027-x64.exe'
}

$Result = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -InstallerTracking @{
  Validator   = 'LastModified'
  ReadVersion = {
    param($Path)
    $Version = (Read-ProductVersionRawFromExe -Path $Path).ToString()
    @{ Version = $Version; RealVersion = $Version.Split('.')[0] }
  }
}
if ($Result.NeedsMetadata) { Get-ReleaseNote -State $Result.CandidateState }
Complete-DumplingsTaskUpdate -Context $Context -Update $Result
