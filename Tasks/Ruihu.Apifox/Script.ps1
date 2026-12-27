param($Context)

# x86
# $Object1 = Invoke-RestMethod -Uri "https://api.apifox.cn/api/v1/configs/client-updates/$($Context.Status.Contains('New') ? '2.6.43' : $Context.LastState.Version)/win32/latest.yml?noCache=$(Get-Random)" -Headers @{
#   'x-system-version'                  = '10.0.22000'
#   'x-running-under-arm64-translation' = 'false'
#   'x-platform'                        = 'win32'
#   'x-arch'                            = 'x86'
# } | ConvertFrom-Yaml
# x64
$Object2 = Invoke-RestMethod -Uri "https://api.apifox.cn/api/v1/configs/client-updates/$($Context.Status.Contains('New') ? '2.6.43' : $Context.LastState.Version)/win64/latest.yml?noCache=$(Get-Random)" -Headers @{
  'x-system-version'                  = '10.0.22000'
  'x-running-under-arm64-translation' = 'false'
  'x-platform'                        = 'win64'
  'x-arch'                            = 'x64'
} | ConvertFrom-Yaml

# if ($Object1.version -ne $Object2.version) {
#   Write-DumplingsTaskLog -Context $Context -Message "x86 version: $($Object1.version)"
#   Write-DumplingsTaskLog -Context $Context -Message "x64 version: $($Object2.version)"
#   throw 'Inconsistent versions detected'
# }

# Version
$Context.CurrentState.Version = $Object2.version

# Installer
# $Context.CurrentState.Installer += [ordered]@{
#   Architecture = 'x86'
#   InstallerUrl = $Object1.files[0].url | ConvertTo-Https
# }
$Context.CurrentState.Installer += [ordered]@{
  Architecture = 'x64'
  InstallerUrl = $Object2.files[0].url | ConvertTo-Https
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $TaskUpdate.CandidateState.ReleaseTime = $Object2.releaseDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    # # ReleaseNotesUrl (zh-CN)
    # $TaskUpdate.CandidateState.Locale += [ordered]@{
    #   Locale = 'zh-CN'
    #   Key    = 'ReleaseNotesUrl'
    #   Value  = $ReleaseNotesUrl = 'https://docs.apifox.com/doc-5807637'
    # }

    Import-DumplingsPlugin 'Browser.Playwright'
    $Object3 = Use-PlaywrightPage -Stealth -Headless {
      param($Page)
      $null = Open-PlaywrightPage -Page $Page -Uri 'https://docs.apifox.com/doc-5807637'
      Read-PlaywrightPageContent -Page $Page
    } | ConvertFrom-Html

    $ReleaseNotesTitleNode = $Object3.SelectSingleNode("//*[@id='$($TaskUpdate.CandidateState.Version.Replace('.', ''))']")
    if ($ReleaseNotesTitleNode) {
      $ReleaseNotesNodes = for ($Node = $ReleaseNotesTitleNode.NextSibling; $Node -and $Node.Name -ne 'h2'; $Node = $Node.NextSibling) { $Node }
      # ReleaseNotes (zh-CN)
      $TaskUpdate.CandidateState.Locale += [ordered]@{
        Locale = 'zh-CN'
        Key    = 'ReleaseNotes'
        Value  = ($ReleaseNotesNodes | Get-TextContent) -replace '(?s)\s*20\d{2}-\d{1,2}-\d{1,2}' | Format-Text
      }

      # # ReleaseNotesUrl (zh-CN)
      # $TaskUpdate.CandidateState.Locale += [ordered]@{
      #   Locale = 'zh-CN'
      #   Key    = 'ReleaseNotesUrl'
      #   Value  = $ReleaseNotesUrl + '#' + $TaskUpdate.CandidateState.Version.Replace('.', '')
      # }
    } else {
      Write-DumplingsTaskLog -Context $Context -Level Warning -Message "No ReleaseNotes (zh-CN) for version $($TaskUpdate.CandidateState.Version)"
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate
