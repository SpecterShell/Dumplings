param($Context)

$Object1 = Invoke-WebRequest -Uri 'https://file.antutu.com/ai/aitutu_pc_v1.dat' | Read-ResponseContent | ConvertFrom-Json -AsHashtable

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$InstallerUrlRaw = [uri]$Object1.url
$Hash = [System.BitConverter]::ToString(
  [System.Security.Cryptography.MD5CryptoServiceProvider]::HashData(
    [System.Text.Encoding]::UTF8.GetBytes("$($InstallerUrlRaw.AbsolutePath)$($Global:DumplingsSecret.AntutuKey)2147483647")
  )
).Replace('-', '').ToLower()
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = $InstallerUrlRaw.AbsoluteUri + '?auth_key=' + $Hash + '&expires=2147483647'
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseNotes (zh-CN)
    $TaskUpdate.CandidateState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $Object1.changelog.GetEnumerator().Where({ $_.Key.StartsWith('line') }).ForEach({ $_.Value }) | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  $Context.InstallerFiles[$TaskUpdate.CandidateState.Installer[0].InstallerUrl] = $InstallerFile = Get-TempFile -Uri $TaskUpdate.CandidateState.Installer[0].InstallerUrl
  # RealVersion
  $TaskUpdate.CandidateState.RealVersion = $InstallerFile | Read-ProductVersionFromExe
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
