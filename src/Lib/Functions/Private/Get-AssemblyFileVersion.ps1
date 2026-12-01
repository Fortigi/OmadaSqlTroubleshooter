function Get-AssemblyFileVersion {
    <#
    .SYNOPSIS
        The file version of a file as a [version], or $null when it has none that parses.

    .DESCRIPTION
        A seam over FileVersionInfo, so Test-AssemblyAlreadyLoaded can be tested with any file
        version. Reads the version resource only; nothing is loaded.

        The numeric FileMajorPart..FilePrivatePart fields are used rather than the FileVersion
        string, which a publisher may suffix with a commit id or a build label.

    .PARAMETER Path
        The file. An empty path (an assembly loaded from memory has no Location) yields $null.

    .OUTPUTS
        [version] or $null.
    #>
    [CmdletBinding()]
    [OutputType([version])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Path
    )

    if ([string]::IsNullOrEmpty($Path) -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return $null
    }

    $Info = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($Path)
    if ($Info.FileMajorPart -eq 0 -and $Info.FileMinorPart -eq 0 -and $Info.FileBuildPart -eq 0 -and $Info.FilePrivatePart -eq 0) {
        return $null
    }

    return [version]::new($Info.FileMajorPart, $Info.FileMinorPart, $Info.FileBuildPart, $Info.FilePrivatePart)
}
