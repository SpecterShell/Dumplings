param($Context)

$Object1 = (Invoke-RestMethod -Uri 'https://go.dev/dl/?mode=json').Where({ $_.stable -eq $true }, 'First')[0]

# Version
$Context.CurrentState.Version = $Object1.version -replace '^go'

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x86'
  InstallerUrl = Join-Uri 'https://go.dev/dl/' $Object1.files.Where({ $_.os -eq 'windows' -and $_.arch -eq '386' -and $_.kind -eq 'installer' }, 'First')[0].filename
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = Join-Uri 'https://go.dev/dl/' $Object1.files.Where({ $_.os -eq 'windows' -and $_.arch -eq 'amd64' -and $_.kind -eq 'installer' }, 'First')[0].filename
}
# $Context.CurrentState.Installer += [ordered]@{
#   Architecture = 'arm'
#   InstallerUrl = Join-Uri 'https://go.dev/dl/' $Object1.files.Where({ $_.os -eq 'windows' -and $_.arch -eq 'arm' -and $_.kind -eq 'installer' }, 'First')[0].filename
# }
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = Join-Uri 'https://go.dev/dl/' $Object1.files.Where({ $_.os -eq 'windows' -and $_.arch -eq 'arm64' -and $_.kind -eq 'installer' }, 'First')[0].filename
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotesUrl
    $Context.CurrentState.Locale += [ordered]@{
      Key   = 'ReleaseNotesUrl'
      Value = 'https://go.dev/doc/devel/release#' + $Object1.version
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $Object2 = Invoke-WebRequest -Uri 'https://go.dev/doc/devel/release' | ConvertFrom-Html

    $ReleaseNotesNode = $Object2.SelectSingleNode("//*[@id='go$($Context.CurrentState.Version)']")
    if ($ReleaseNotesNode) {
      if ($ReleaseNotesNode.Name -eq 'h2') {
        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNode.SelectSingleNode('./following-sibling::p[1]') | Get-TextContent | Format-Text
        }
      } else {
        # ReleaseNotes (en-US)
        $Context.CurrentState.Locale += [ordered]@{
          Locale = 'en-US'
          Key    = 'ReleaseNotes'
          Value  = $ReleaseNotesNode | Get-TextContent | Format-Text
        }
      }

      # ReleaseTime
      $Context.CurrentState.ReleaseTime = [regex]::Match($ReleaseNotesNode.InnerText, '(20\d{2}-\d{1,2}-\d{1,2})').Groups[1].Value | Get-Date -Format 'yyyy-MM-dd'
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (en-US) and ReleaseTime for version $($Context.CurrentState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
