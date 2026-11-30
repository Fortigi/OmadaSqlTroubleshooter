function Resolve-AssemblyLoadAction {
    <#
    .SYNOPSIS
        Decides what to do when an assembly file is about to be loaded and one with the same name
        may already be in the session.

    .DESCRIPTION
        PowerShell 7 holds every assembly in one load context, one version per name. When another
        module (OmadaWeb.PS, OmadaSql.PS) loaded the same assembly first, Assembly.LoadFrom does not
        load this module's file: for a newer file it silently returns the older, already-loaded
        assembly, and for an older file it fails with "Assembly with same name is already loaded".
        Swallowing that error, as this module used to, meant running on whatever was loaded first.

          Load      Nothing by that name is loaded: load the file.
          Reuse     The loaded copy is the same or newer: use it.
          Conflict  The loaded copy is older than the file. It cannot be replaced in a running
                    session, so the caller reports it instead of running on it.

        The same rule as OmadaWeb.PS's Resolve-AssemblyLoadAction, with one addition: when the
        assembly versions are equal, the file versions decide. ScriptDom keeps assembly version
        18.0.0.0 in every 180.x package, so without the file version an older parser would always
        look like "the same".

        Pure, so the decision is tested without loading anything.

    .PARAMETER RequestedVersion
        The assembly version of the file about to be loaded.

    .PARAMETER LoadedVersion
        The assembly version already loaded under the same name, or $null when none is.

    .PARAMETER RequestedFileVersion
        The file version of the file about to be loaded, or $null when it has none.

    .PARAMETER LoadedFileVersion
        The file version of the loaded assembly, or $null when it has none.

    .OUTPUTS
        [string] Load, Reuse or Conflict.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [version]$RequestedVersion,

        [Parameter(Mandatory = $false)]
        [AllowNull()]
        [version]$LoadedVersion,

        [Parameter(Mandatory = $false)]
        [AllowNull()]
        [version]$RequestedFileVersion,

        [Parameter(Mandatory = $false)]
        [AllowNull()]
        [version]$LoadedFileVersion
    )

    if ($null -eq $LoadedVersion) {
        return "Load"
    }

    if ($LoadedVersion -gt $RequestedVersion) {
        return "Reuse"
    }

    if ($LoadedVersion -lt $RequestedVersion) {
        return "Conflict"
    }

    # Same assembly version. Only a file version that is known on both sides and lower on the loaded
    # side proves the loaded copy is older; without both there is nothing to tell them apart by.
    if ($null -ne $RequestedFileVersion -and $null -ne $LoadedFileVersion -and $LoadedFileVersion -lt $RequestedFileVersion) {
        return "Conflict"
    }

    return "Reuse"
}
