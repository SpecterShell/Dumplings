param([string]$Version, [string]$Locale)

$VersionToken = [regex]::Escape($Version)
switch -CaseSensitive ($Locale) {
  'en-US' {
    $Feed = 'https://krita.org/en/index.xml'
    $Title = "^Krita $VersionToken Released!?$"
  }
  'zh-CN' {
    $Feed = 'https://krita.org/zh-cn/index.xml'
    $Title = "^Krita $VersionToken \u6B63\u5F0F\u7248\u5DF2\u7ECF\u63A8\u51FA$"
  }
  default { throw "Unsupported Krita release locale: $Locale" }
}

# Both feeds carry other posts, including Android-only releases and longer patch numbers.
Invoke-RestMethod -Uri $Feed -ErrorAction Stop |
  Where-Object { (($_['title'])?.InnerText)?.Trim() -cmatch $Title } |
  Select-Object -First 1
