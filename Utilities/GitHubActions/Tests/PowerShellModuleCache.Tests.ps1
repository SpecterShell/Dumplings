BeforeAll {
  $Script:ModulePath = Join-Path $PSScriptRoot '..' 'PowerShellModuleCache.psm1'
  Import-Module $Script:ModulePath -Force
  Import-Module Microsoft.PowerShell.PSResourceGet -ErrorAction Stop

  function Write-TestPowerShellModule {
    param (
      [Parameter(Mandatory)][string]$Root,
      [Parameter(Mandatory)][string]$Name,
      [Parameter(Mandatory)][string]$Version,
      [Parameter(Mandatory)][string]$Command
    )

    $ModuleDirectory = [System.IO.Path]::Combine($Root, $Name, $Version)
    $null = New-Item -Path $ModuleDirectory -ItemType Directory -Force
    Set-Content -LiteralPath (Join-Path $ModuleDirectory "${Name}.psm1") -Value "function ${Command} { '${Name}' }; Export-ModuleMember -Function ${Command}"
    New-ModuleManifest -Path (Join-Path $ModuleDirectory "${Name}.psd1") -RootModule "${Name}.psm1" -ModuleVersion $Version -FunctionsToExport $Command
  }
}

Describe 'GitHub Actions PowerShell module cache' {
  BeforeEach {
    $Script:OriginalModulePath = $env:PSModulePath
    $CaseRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
    $Script:CachePath = Join-Path $CaseRoot 'Modules'
    $Script:EnvironmentPath = Join-Path $CaseRoot 'github-env'
    $Script:LockPath = Join-Path $CaseRoot 'PowerShellModules.psd1'
    $null = New-Item -Path $CaseRoot -ItemType Directory
    Set-Content -LiteralPath $Script:LockPath -Value @'
@{
  Modules = @(
    @{
      Name = 'TestCacheModule'
      Version = '1.2.3'
      RequiredCommands = @('Get-TestCacheValue')
    }
  )
}
'@
  }

  AfterEach {
    Remove-Module -Name TestCacheModule -Force -ErrorAction SilentlyContinue
    $env:PSModulePath = $Script:OriginalModulePath
  }

  It 'uses a valid cache hit without accessing PowerShell Gallery' {
    Write-TestPowerShellModule -Root $Script:CachePath -Name TestCacheModule -Version 1.2.3 -Command Get-TestCacheValue
    Mock -ModuleName PowerShellModuleCache Save-PSResource { throw 'PowerShell Gallery must not be accessed' }

    Initialize-DumplingsPowerShellModuleCache -LockPath $Script:LockPath -CachePath $Script:CachePath -CacheHit $true -GitHubEnvironmentPath $Script:EnvironmentPath

    Should -Invoke -ModuleName PowerShellModuleCache Save-PSResource -Times 0 -Exactly
    Get-TestCacheValue | Should -BeExactly 'TestCacheModule'
    Get-Content -LiteralPath $Script:EnvironmentPath -Raw | Should -Match '^PSModulePath='
  }

  It 'downloads the exact locked version after a cache miss' {
    Mock -ModuleName PowerShellModuleCache Save-PSResource {
      Write-TestPowerShellModule -Root $Path -Name $Name[0] -Version $Version -Command Get-TestCacheValue
    }

    Initialize-DumplingsPowerShellModuleCache -LockPath $Script:LockPath -CachePath $Script:CachePath -CacheHit $false

    Should -Invoke -ModuleName PowerShellModuleCache Save-PSResource -Times 1 -Exactly -ParameterFilter {
      $Name[0] -ceq 'TestCacheModule' -and $Version -ceq '1.2.3' -and $Repository[0] -ceq 'PSGallery' -and $TrustRepository -and $AcceptLicense
    }
    Get-TestCacheValue | Should -BeExactly 'TestCacheModule'
  }

  It 'rejects an incomplete cache hit without falling back to PowerShell Gallery' {
    Mock -ModuleName PowerShellModuleCache Save-PSResource { throw 'PowerShell Gallery must not be accessed' }

    { Initialize-DumplingsPowerShellModuleCache -LockPath $Script:LockPath -CachePath $Script:CachePath -CacheHit $true } |
      Should -Throw '*cached PowerShell module manifest does not exist*'

    Should -Invoke -ModuleName PowerShellModuleCache Save-PSResource -Times 0 -Exactly
  }

  It 'rejects a missing export even when a previously loaded copy provides it' {
    $PreviousCache = Join-Path $TestDrive 'PreviousCache'
    Write-TestPowerShellModule -Root $PreviousCache -Name TestCacheModule -Version 1.2.3 -Command Get-TestCacheValue
    Initialize-DumplingsPowerShellModuleCache -LockPath $Script:LockPath -CachePath $PreviousCache -CacheHit $true
    Write-TestPowerShellModule -Root $Script:CachePath -Name TestCacheModule -Version 1.2.3 -Command Get-UnrelatedCacheValue

    { Initialize-DumplingsPowerShellModuleCache -LockPath $Script:LockPath -CachePath $Script:CachePath -CacheHit $true -GitHubEnvironmentPath $Script:EnvironmentPath } |
      Should -Throw '*does not export the required command*'

    Test-Path -LiteralPath $Script:EnvironmentPath | Should -BeFalse
  }

  It 'retries an unsuccessful Gallery download and reports the package and version' {
    Mock -ModuleName PowerShellModuleCache Save-PSResource { throw 'Gallery unavailable' }
    Mock -ModuleName PowerShellModuleCache Start-Sleep {}

    { Initialize-DumplingsPowerShellModuleCache -LockPath $Script:LockPath -CachePath $Script:CachePath -CacheHit $false -GitHubEnvironmentPath $Script:EnvironmentPath } |
      Should -Throw "*'TestCacheModule' version '1.2.3' after 3 attempts: Gallery unavailable*"

    Should -Invoke -ModuleName PowerShellModuleCache Save-PSResource -Times 3 -Exactly
    Should -Invoke -ModuleName PowerShellModuleCache Start-Sleep -Times 2 -Exactly
    Test-Path -LiteralPath $Script:EnvironmentPath | Should -BeFalse
  }
}
