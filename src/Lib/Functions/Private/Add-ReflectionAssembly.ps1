function Add-ReflectionAssembly {
    <#
    .SYNOPSIS
        Loads an assembly into the session, refusing to run on an older copy another module loaded.

    .DESCRIPTION
        For LoadFrom with a file path, Test-AssemblyAlreadyLoaded decides first: a same-or-newer copy
        already in the session is used as it is, an older one is a terminating error that names where
        it came from. Only then is the file loaded, and any error from that load is no longer
        swallowed: "Assembly with same name is already loaded" used to be, which is how this module
        ran on OmadaWeb.PS's older WebView2 without a trace (see Resolve-AssemblyLoadAction).

        LoadFile and LoadWithPartialName are unchanged.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true,
            Position = 0,
            HelpMessage = "Path or name of the assembly to load")]
        [String]$Object,
        [Parameter(Mandatory = $false,
            Position = 1,
            HelpMessage = "Load type: LoadFrom (default) or LoadFile")]
        [ValidateSet("LoadFrom", "LoadFile", "LoadWithPartialName")]
        [String]$Type = "LoadFrom"
    )

    if ($Type -eq "LoadFrom") {
        if (Test-AssemblyAlreadyLoaded -Path $Object) {
            return
        }
        [void][Reflection.Assembly]::LoadFrom($Object)
        return
    }

    try {
        if ($Type -eq "LoadWithPartialName") {
            [void][Reflection.Assembly]::LoadWithPartialName($Object)
        }
        else {
            [void][Reflection.Assembly]::LoadFile($Object)
        }
    }
    catch {
        if ($_.Exception.Message -like '*Assembly with same name is already loaded*') {}
        else { throw $_.Exception.Message }
    }
}
