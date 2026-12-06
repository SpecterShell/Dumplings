# PSScriptAnalyzer OTBS formatting with the repository's two-space indentation.
# Keep command spelling independent of the modules installed on the formatter's host.
@{
  IncludeRules = @('PSPlaceOpenBrace', 'PSPlaceCloseBrace', 'PSUseConsistentIndentation', 'PSUseConsistentWhitespace', 'PSAlignAssignmentStatement')
  Rules        = @{
    PSPlaceOpenBrace           = @{ Enable = $true; OnSameLine = $true; NewLineAfter = $true; IgnoreOneLineBlock = $true }
    PSPlaceCloseBrace          = @{ Enable = $true; NewLineAfter = $false; IgnoreOneLineBlock = $true; NoEmptyLineBefore = $false }
    PSUseConsistentIndentation = @{ Enable = $true; Kind = 'space'; IndentationSize = 2; PipelineIndentation = 'IncreaseIndentationForFirstPipeline' }
    PSUseConsistentWhitespace  = @{
      Enable                                  = $true
      CheckInnerBrace                         = $true
      CheckOpenBrace                          = $true
      CheckOpenParen                          = $true
      CheckOperator                           = $true
      CheckPipe                               = $true
      CheckPipeForRedundantWhitespace         = $false
      CheckSeparator                          = $true
      CheckParameter                          = $false
      IgnoreAssignmentOperatorInsideHashTable = $true
    }
    PSAlignAssignmentStatement = @{ Enable = $true; CheckHashtable = $true }
  }
}
