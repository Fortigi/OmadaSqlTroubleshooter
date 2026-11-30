BeforeAll {
    $ParentPath = Split-Path -Path $PSScriptRoot -Parent
    . (Join-Path $ParentPath -ChildPath "src\Lib\Functions\Private\Get-ScriptDomUnavailableMessage.ps1")
    $Script:Base = "The T-SQL parser could not be installed or loaded, so client-side syntax validation is switched off for this session. Everything else works as usual."
}

Describe 'Get-ScriptDomUnavailableMessage' -Tag 'Unit' {
    It 'Should return the plain warning when there is no reason (<Case>)' -ForEach @(
        @{ Case = 'null'; Reason = $null }
        @{ Case = 'empty'; Reason = '' }
        @{ Case = 'whitespace'; Reason = "  `r`n" }
    ) {
        Get-ScriptDomUnavailableMessage -Reason $Reason | Should -BeExactly $Script:Base
    }

    It 'Should return the plain warning when no reason is passed at all' {
        Get-ScriptDomUnavailableMessage | Should -BeExactly $Script:Base
    }

    It 'Should append the reason, trimmed, so the log says which module loaded the older parser' {
        Get-ScriptDomUnavailableMessage -Reason "  'Microsoft.SqlServer.TransactSql.ScriptDom' is already loaded from 'C:\x\OmadaSql.PS'.`r`n" |
            Should -BeExactly ("{0} Reason: 'Microsoft.SqlServer.TransactSql.ScriptDom' is already loaded from 'C:\x\OmadaSql.PS'." -f $Script:Base)
    }
}
