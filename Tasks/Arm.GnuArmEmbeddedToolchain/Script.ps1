param($Context)

$Packages = Invoke-RestMethod -Uri 'https://gitlab.arm.com/api/v4/projects/tooling%2Fgnu-toolchains-for-arm/packages?package_name=gnu-toolchain&per_page=100&order_by=created_at&sort=desc' -UserAgent $WinGetUserAgent
$Package = $Packages | Where-Object -FilterScript { $_.version -match '^\d+\.\d+\.[Rr]el\d+$' } | Sort-Object -Property { [ChunkVersion]($_.version -replace '[Rr]el', '') } -Bottom 1
$Files = Invoke-RestMethod -Uri "https://gitlab.arm.com/api/v4/projects/tooling%2Fgnu-toolchains-for-arm/packages/$($Package.id)/package_files?per_page=100" -UserAgent $WinGetUserAgent
$MsiFile = $Files | Where-Object -FilterScript { $_.file_name -match '^arm-gnu-toolchain-.*-mingw-w64-x86_64-arm-none-eabi\.msi$' } | Select-Object -First 1

# Version
$Context.CurrentState.Version = $Package.version -replace '\.[Rr]el(\d+)$', '.Rel$1'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture  = 'x64'
  InstallerType = 'wix'
  InstallerUrl  = "https://gitlab.arm.com/api/v4/projects/tooling%2Fgnu-toolchains-for-arm/packages/generic/gnu-toolchain/$($Package.version)/$($MsiFile.file_name)"
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -CurrentState $Context.CurrentState -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $MsiFile.created_at | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # ReleaseNotesUrl (en-US)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotesUrl'
      Value  = "https://gitlab.arm.com/tooling/gnu-toolchains-for-arm/-/blob/releases/$($Package.version)/release_notes.md"
    }

    $ReleaseNotesDocument = (Invoke-WebRequest -Uri "https://gitlab.arm.com/api/v4/projects/tooling%2Fgnu-toolchains-for-arm/repository/files/release_notes.md/raw?ref=releases%2F$($Package.version)" -UserAgent $WinGetUserAgent).Content | Convert-MarkdownToHtml -Extensions 'advanced', 'hardlinebreak'
    $StartNode = $ReleaseNotesDocument.SelectSingleNode('./h2[starts-with(normalize-space(.), "Component Updates")]')
    if ($StartNode) {
      $ReleaseNotesNodes = for ($Node = $StartNode; $Node -and -not ($Node.Name -eq 'h2' -and $Node.InnerText -match '^\s*(?:Ask Questions|Report Bugs|Host Support)\s*$'); $Node = $Node.NextSibling) {
        if ($Node.Name -eq 'h3' -and $Node.InnerText -match '^\s*General Notes\s*$') { break }
        if ($Node.Name -eq 'h2') {
          $NextElement = $Node.NextSibling
          while ($NextElement -and $NextElement.NodeType -eq 'Text' -and [string]::IsNullOrWhiteSpace($NextElement.InnerText)) { $NextElement = $NextElement.NextSibling }
          if (-not $NextElement -or $NextElement.Name -eq 'h2') { continue }
        }
        $Node
      }
      # ReleaseNotes (en-US)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'en-US'
        Key    = 'ReleaseNotes'
        Value  = $ReleaseNotesNodes | Get-TextContent | Format-Text
      }
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
