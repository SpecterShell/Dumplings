param($Context)

# x64
$Object1 = (Invoke-WebRequest -Uri 'https://proton.me/download/drive/windows/x64/v1/version.json' | Read-ResponseContent | ConvertFrom-Json -AsHashtable).Releases.Where({ $_.CategoryName -eq 'Stable' }, 'First')[0]
# arm64
$Object2 = (Invoke-WebRequest -Uri 'https://proton.me/download/drive/windows/arm64/v1/version.json' | Read-ResponseContent | ConvertFrom-Json -AsHashtable).Releases.Where({ $_.CategoryName -eq 'Stable' }, 'First')[0]

if ($Object1.Version -ne $Object2.Version) {
  Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object1.Version)"
  Write-DumplingsTaskLog -Context $Context -Message "arm64 version: $($Object2.Version)"
  throw 'Inconsistent versions detected'
}

# Version
$Context.CurrentState.Version = $Object1.Version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object1.File.Url | ConvertTo-UnescapedUri
}
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'arm64'
  InstallerUrl = $Object2.File.Url | ConvertTo-UnescapedUri
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.ReleaseDate | Get-Date -Format 'yyyy-MM-dd'

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = (
        $Object1.ReleaseNotes | ForEach-Object -Process {
          $TypeName = switch ($_.Type) {
            'Improvement' { 'Improvements' }
            'Fix' { 'Bug Fixes' }
            'Feature' { 'New Features' }
            Default { $_ }
          }
          "${TypeName}`n$($_.Notes | ConvertTo-UnorderedList)"
        }
      ) -join "`n" | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
