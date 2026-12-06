param($Context)

$Prefix = 'https://download.flowygpt.cn/flowy/'

$Object1 = Invoke-RestMethod -Uri "${Prefix}beta.yml" | ConvertFrom-Yaml

# Version
$Context.CurrentState.Version = $Object1.version

# Installer
$Context.CurrentState.Installer += [ordered]@{
  InstallerUrl = Join-Uri $Prefix $Object1.files[0].url
}

$TaskUpdate = Get-DumplingsTaskUpdate -Context $Context -RecordCheck
if ($TaskUpdate.NeedsMetadata) {
  try {
    # ReleaseTime
    $Context.CurrentState.ReleaseTime = $Object1.releaseDate | Get-Date -AsUTC
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }

  try {
    $ReleaseNotes = Use-PlaywrightPage -Stealth -Headless {
      param($Page)

      $null = Open-PlaywrightPage -Page $Page -Uri 'https://www.flowyaipc.com/download'

      $null = Wait-PlaywrightTask -Task $Page.Locator('xpath=/html/body/div[2]/div/button').ClickAsync()
      $null = Wait-PlaywrightTask -Task $Page.Locator('xpath=/html/body/div[2]/div/div/button[1]').ClickAsync()
      $null = Wait-PlaywrightTask -Task $Page.Locator("xpath=//h3[contains(., '$($Context.CurrentState.Version)')]").ClickAsync()
      $English = Read-PlaywrightLocator -Page $Page -Selector "xpath=//h3[contains(., '$($Context.CurrentState.Version)')]/following-sibling::*[1]"

      $null = Wait-PlaywrightTask -Task $Page.Locator('xpath=/html/body/div[2]/div/button').ClickAsync()
      $null = Wait-PlaywrightTask -Task $Page.Locator('xpath=/html/body/div[2]/div/div/button[2]').ClickAsync()
      $null = Wait-PlaywrightTask -Task $Page.Locator("xpath=//h3[contains(., '$($Context.CurrentState.Version)')]").ClickAsync()
      [pscustomobject]@{
        English = $English
        Chinese = Read-PlaywrightLocator -Page $Page -Selector "xpath=//h3[contains(., '$($Context.CurrentState.Version)')]/following-sibling::*[1]"
      }
    }

    # ReleaseNotes (en-US)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'en-US'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotes.English | ConvertFrom-Html | Get-TextContent | Format-Text
    }

    # ReleaseNotes (zh-CN)
    $Context.CurrentState.Locale += [ordered]@{
      Locale = 'zh-CN'
      Key    = 'ReleaseNotes'
      Value  = $ReleaseNotes.Chinese | ConvertFrom-Html | Get-TextContent | Format-Text
    }
  } catch {
    Write-DumplingsTaskWarning -Context $Context -ErrorRecord $_
  }
}
Complete-DumplingsTaskUpdate -Context $Context -Update $TaskUpdate -CurrentState $Context.CurrentState
