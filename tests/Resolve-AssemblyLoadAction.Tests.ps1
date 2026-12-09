# The rule behind Add-ReflectionAssembly: whether this module may load an assembly file, reuse the
# copy another module already loaded into the session, or must refuse to run on it. Mirrors
# OmadaWeb.PS's Resolve-AssemblyLoadAction, plus the file-version tie-break ScriptDom needs. The
# versions are invented: only their order matters.

BeforeAll {
    $ParentPath = Split-Path -Path $PSScriptRoot -Parent
    . (Join-Path $ParentPath -ChildPath "src\Lib\Functions\Private\Resolve-AssemblyLoadAction.ps1")
}

Describe 'Resolve-AssemblyLoadAction' -Tag 'Unit' {
    It 'Should load when nothing by that name is loaded' {
        Resolve-AssemblyLoadAction -RequestedVersion '1.0.2000.0' -LoadedVersion $null | Should -Be 'Load'
    }

    It 'Should load when the loaded version is not passed at all' {
        Resolve-AssemblyLoadAction -RequestedVersion '1.0.2000.0' | Should -Be 'Load'
    }

    It 'Should load when nothing is loaded, whatever the file versions say' {
        Resolve-AssemblyLoadAction -RequestedVersion '1.0.2000.0' -LoadedVersion $null -RequestedFileVersion '1.0.2000.0' -LoadedFileVersion '9.0.0.0' | Should -Be 'Load'
    }

    It 'Should reuse a loaded newer assembly version, even with an older file version' {
        Resolve-AssemblyLoadAction -RequestedVersion '1.0.2000.0' -LoadedVersion '1.0.2000.1' -RequestedFileVersion '5.0.0.0' -LoadedFileVersion '1.0.0.0' | Should -Be 'Reuse'
    }

    It 'Should report a loaded older assembly version as a conflict, even with a newer file version' {
        # The case this module used to swallow: OmadaWeb.PS loaded an older WebView2 first, and
        # LoadFrom silently returned it instead of this module's newer file.
        Resolve-AssemblyLoadAction -RequestedVersion '1.0.2000.0' -LoadedVersion '1.0.1999.9' -RequestedFileVersion '1.0.0.0' -LoadedFileVersion '5.0.0.0' | Should -Be 'Conflict'
    }

    It 'Should reuse an equal assembly version with an equal file version' {
        Resolve-AssemblyLoadAction -RequestedVersion '18.0.0.0' -LoadedVersion '18.0.0.0' -RequestedFileVersion '18.0.140.0' -LoadedFileVersion '18.0.140.0' | Should -Be 'Reuse'
    }

    It 'Should reuse an equal assembly version with a newer file version' {
        Resolve-AssemblyLoadAction -RequestedVersion '18.0.0.0' -LoadedVersion '18.0.0.0' -RequestedFileVersion '18.0.117.0' -LoadedFileVersion '18.0.140.0' | Should -Be 'Reuse'
    }

    It 'Should report an equal assembly version with an older file version as a conflict' {
        # ScriptDom: every 180.x package is assembly version 18.0.0.0, so only the file version shows
        # that OmadaSql.PS loaded an older parser first.
        Resolve-AssemblyLoadAction -RequestedVersion '18.0.0.0' -LoadedVersion '18.0.0.0' -RequestedFileVersion '18.0.140.0' -LoadedFileVersion '18.0.139.9' | Should -Be 'Conflict'
    }

    It 'Should reuse an equal assembly version when the <Side> file version is unknown' -ForEach @(
        @{ Side = 'requested'; Requested = $null; Loaded = '18.0.117.0' }
        @{ Side = 'loaded'; Requested = '18.0.140.0'; Loaded = $null }
        @{ Side = 'both'; Requested = $null; Loaded = $null }
    ) {
        Resolve-AssemblyLoadAction -RequestedVersion '18.0.0.0' -LoadedVersion '18.0.0.0' -RequestedFileVersion $Requested -LoadedFileVersion $Loaded | Should -Be 'Reuse'
    }
}
