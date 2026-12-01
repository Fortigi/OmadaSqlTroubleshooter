# Builds real, tiny assemblies with a chosen identity for the assembly-loading tests.
#
# Add-ReflectionAssembly's job is to stop .NET from silently handing this module an older copy of an
# assembly another module loaded first. That is runtime behaviour, so it is tested against the
# runtime: these are real assemblies, compiled with Roslyn, each under a name no other test (or
# module) uses, so loading them into the test session cannot collide with anything else.

function New-TestAssembly {
    <#
        Compiles an empty library with the given assembly and file version and returns its path.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [string]$Directory,

        [Parameter(Mandatory = $true)]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [string]$Version,

        [Parameter(Mandatory = $true)]
        [string]$FileVersion
    )

    $null = New-Item -Path $Directory -ItemType Directory -Force
    $Path = Join-Path $Directory -ChildPath ('{0}.dll' -f $Name)
    $Source = @"
[assembly: System.Reflection.AssemblyVersion("$Version")]
[assembly: System.Reflection.AssemblyFileVersion("$FileVersion")]
namespace $($Name -replace '[^A-Za-z0-9_]', '_') { public static class Marker { } }
"@

    # Roslyn directly rather than Add-Type -OutputAssembly: Add-Type gives the assembly a random
    # name, and these tests need two files that share a name and differ only in version. Roslyn
    # ships with PowerShell 7 (it is what Add-Type compiles with), so this needs nothing installed.
    $null = [Microsoft.CodeAnalysis.CSharp.CSharpSyntaxTree]
    $Tree = [Microsoft.CodeAnalysis.CSharp.CSharpSyntaxTree]::ParseText($Source)
    $Reference = [Microsoft.CodeAnalysis.MetadataReference]::CreateFromFile([object].Assembly.Location)
    $Options = [Microsoft.CodeAnalysis.CSharp.CSharpCompilationOptions]::new([Microsoft.CodeAnalysis.OutputKind]::DynamicallyLinkedLibrary)
    $Compilation = [Microsoft.CodeAnalysis.CSharp.CSharpCompilation]::Create($Name, [Microsoft.CodeAnalysis.SyntaxTree[]]@($Tree), [Microsoft.CodeAnalysis.MetadataReference[]]@($Reference), $Options)

    # The Win32 version resource has to be emitted explicitly: csc adds it by default, the API does
    # not. On Windows FileVersionInfo reads the file version from that resource only (on Linux it
    # falls back to the AssemblyFileVersion attribute), so without it Windows sees no file version at
    # all. The real WebView2 and ScriptDom assemblies all carry one.
    $Stream = [System.IO.File]::Create($Path)
    $Resource = $Compilation.CreateDefaultWin32Resources($true, $true, $null, $null)
    try {
        $Result = $Compilation.Emit($Stream, $null, $null, $Resource)
    }
    finally {
        $Resource.Dispose()
        $Stream.Dispose()
    }
    if (-not $Result.Success) {
        throw ("Could not compile test assembly '{0}': {1}" -f $Name, (($Result.Diagnostics | ForEach-Object { $_.ToString() }) -join '; '))
    }
    return $Path
}

function New-TestAssemblyName {
    'OsqtLoadRule_{0}' -f ([guid]::NewGuid().ToString('N'))
}

function Get-TestAssemblyRoot {
    <#
        A fresh folder for assemblies a test will LOAD, outside Pester's TestDrive.

        Windows keeps a loaded assembly's file locked until the process exits, and an assembly cannot
        be unloaded from the default load context. Loaded from TestDrive, Pester's cleanup of TestDrive
        then fails with "Access to the path ... is denied" and marks the whole test file as failed,
        even though every test in it passed. Folders left behind by earlier runs, whose process has
        ended and so no longer holds the files, are removed here on a best-effort basis.
    #>
    $Base = Join-Path ([System.IO.Path]::GetTempPath()) -ChildPath 'OsqtLoadRuleTests'
    if (Test-Path -LiteralPath $Base -PathType Container) {
        Get-ChildItem -LiteralPath $Base -Directory | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    }
    $Root = Join-Path $Base -ChildPath ([guid]::NewGuid().ToString('N'))
    $null = New-Item -Path $Root -ItemType Directory -Force
    return $Root
}
