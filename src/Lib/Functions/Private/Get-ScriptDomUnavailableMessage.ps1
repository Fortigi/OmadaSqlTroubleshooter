function Get-ScriptDomUnavailableMessage {
    <#
    .SYNOPSIS
        The one warning logged when client-side T-SQL syntax validation is switched off, with the
        reason when there is one. Pure.

    .DESCRIPTION
        Install-ScriptDom reports a failed download itself and returns $false, so there is no reason
        to add then. An exception from loading the assembly is different: the usual one is another
        module (OmadaSql.PS) having loaded an older ScriptDom into this session first, and
        Add-ReflectionAssembly's message names that module's file. Without it in the log, the
        warning would not say what to do.

    .PARAMETER Reason
        The exception message, or $null / empty when there is none.

    .OUTPUTS
        [string]
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $false)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Reason
    )

    $Message = "The T-SQL parser could not be installed or loaded, so client-side syntax validation is switched off for this session. Everything else works as usual."
    if ([string]::IsNullOrWhiteSpace($Reason)) {
        return $Message
    }

    return ("{0} Reason: {1}" -f $Message, $Reason.Trim())
}
