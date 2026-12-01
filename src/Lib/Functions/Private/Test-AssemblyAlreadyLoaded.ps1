function Test-AssemblyAlreadyLoaded {
    <#
    .SYNOPSIS
        Whether an assembly file need not be loaded because the session already holds a usable
        copy of it; throws when the session holds an older one.

    .DESCRIPTION
        See Resolve-AssemblyLoadAction for the rule and why it exists. Only files are considered: a
        name that is not an existing file is left to Assembly.LoadFrom, unchanged.

    .PARAMETER Path
        The assembly file about to be loaded.

    .OUTPUTS
        [bool] $true to skip loading (a usable copy is loaded), $false to load the file.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return $false
    }

    $Requested = Get-AssemblyFileName -Path $Path
    $Loaded = Get-LoadedAssembly -Name $Requested.Name
    if ($null -eq $Loaded) {
        return $false
    }

    $LoadedVersion = $Loaded.GetName().Version
    $RequestedFileVersion = Get-AssemblyFileVersion -Path $Path
    $LoadedFileVersion = Get-AssemblyFileVersion -Path $Loaded.Location

    $Action = Resolve-AssemblyLoadAction -RequestedVersion $Requested.Version -LoadedVersion $LoadedVersion -RequestedFileVersion $RequestedFileVersion -LoadedFileVersion $LoadedFileVersion
    if ($Action -eq "Conflict") {
        throw ("'{0}' {1} (file {2}) is already loaded in this PowerShell session from '{3}', which is older than the {4} (file {5}) this module needs. .NET cannot load a second version of an assembly into a running session. Start a new PowerShell session, or update the module that loaded the older version." -f $Requested.Name, $LoadedVersion, $LoadedFileVersion, $Loaded.Location, $Requested.Version, $RequestedFileVersion)
    }

    "{0} - '{1}' {2} (file {3}) is already loaded from '{4}'; using it instead of {5} (file {6}) from '{7}'" -f $MyInvocation.MyCommand, $Requested.Name, $LoadedVersion, $LoadedFileVersion, $Loaded.Location, $Requested.Version, $RequestedFileVersion, $Path | Write-Verbose
    return $true
}
