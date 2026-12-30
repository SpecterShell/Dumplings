@{
  Modules = @(
    # Pester 6.3.0+ is required: 6.2.0 dot-sources Invoke-InNewScriptScope, leaking $p/$d into caller scope and breaking repeat runs.
    @{ Name = 'Pester'; Version = '6.3.0'; RequiredCommands = @('Invoke-Pester') }
    @{ Name = 'PSScriptAnalyzer'; Version = '1.25.0'; RequiredCommands = @('Invoke-ScriptAnalyzer') }
  )
}
