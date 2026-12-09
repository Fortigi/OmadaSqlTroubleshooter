# Regression: OmadaSqlTroubleshooter imports OmadaWeb.PS, and both load their own WebView2 into the
# same PowerShell session; OmadaSql.PS does the same with ScriptDom. When the other module loaded an
# older copy first, Assembly.LoadFrom of this module's newer file silently returned the older
# assembly (and for an older file threw "Assembly with same name is already loaded", which this
# function swallowed). Either way the module ran on bits it had not pinned, without a trace.
#
# These tests load real assemblies, compiled per test under a unique name (AssemblyLoadTestAssembly.ps1),
# so they exercise what the runtime actually does rather than what a mock says it does.

BeforeAll {
    $ParentPath = Split-Path -Path $PSScriptRoot -Parent
    foreach ($Function in @('Add-ReflectionAssembly', 'Test-AssemblyAlreadyLoaded', 'Resolve-AssemblyLoadAction', 'Get-AssemblyFileName', 'Get-LoadedAssembly', 'Get-AssemblyFileVersion')) {
        . (Join-Path $ParentPath -ChildPath ("src\Lib\Functions\Private\{0}.ps1" -f $Function))
    }
    . (Join-Path $PSScriptRoot -ChildPath 'AssemblyLoadTestAssembly.ps1')

    # Not TestDrive: the assemblies loaded below stay locked on Windows until the process exits, and
    # Pester would fail the whole file when it cannot delete them (see Get-TestAssemblyRoot).
    $Script:AssemblyRoot = Get-TestAssemblyRoot

    function Get-LoadedCopy {
        param([string]$Name)
        @([System.AppDomain]::CurrentDomain.GetAssemblies() | Where-Object { $_.GetName().Name -eq $Name })
    }
}

AfterAll {
    # Best effort: on Windows the loaded files are still locked here; the next run removes them.
    Remove-Item -LiteralPath $Script:AssemblyRoot -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Add-ReflectionAssembly -Type LoadFrom' -Tag 'Unit' {
    BeforeEach {
        $Script:Name = New-TestAssemblyName
        $Script:Root = Join-Path $Script:AssemblyRoot -ChildPath $Script:Name
    }

    It 'Should load an assembly nothing else has loaded' {
        $Path = New-TestAssembly -Directory (Join-Path $Script:Root 'own') -Name $Script:Name -Version '1.0.0.0' -FileVersion '1.0.0.0'

        Add-ReflectionAssembly -Object $Path

        $Loaded = Get-LoadedCopy -Name $Script:Name
        $Loaded.Count | Should -Be 1
        $Loaded[0].Location | Should -Be $Path
    }

    It 'Should refuse to run on an older assembly version another module loaded first' {
        $Other = New-TestAssembly -Directory (Join-Path $Script:Root 'other') -Name $Script:Name -Version '1.0.0.0' -FileVersion '1.0.0.0'
        $Own = New-TestAssembly -Directory (Join-Path $Script:Root 'own') -Name $Script:Name -Version '2.0.0.0' -FileVersion '2.0.0.0'
        [void][Reflection.Assembly]::LoadFrom($Other)

        { Add-ReflectionAssembly -Object $Own } | Should -Throw -ExpectedMessage ("*'{0}' 1.0.0.0 (file 1.0.0.0) is already loaded*from '{1}'*older than the 2.0.0.0 (file 2.0.0.0)*Start a new PowerShell session*" -f $Script:Name, $Other)
    }

    It 'Should refuse an equal assembly version whose loaded file version is older' {
        # ScriptDom: assembly version 18.0.0.0 in every 180.x package.
        $Other = New-TestAssembly -Directory (Join-Path $Script:Root 'other') -Name $Script:Name -Version '18.0.0.0' -FileVersion '18.0.117.0'
        $Own = New-TestAssembly -Directory (Join-Path $Script:Root 'own') -Name $Script:Name -Version '18.0.0.0' -FileVersion '18.0.140.0'
        [void][Reflection.Assembly]::LoadFrom($Other)

        { Add-ReflectionAssembly -Object $Own } | Should -Throw -ExpectedMessage '*(file 18.0.117.0) is already loaded*(file 18.0.140.0) this module needs*'
    }

    It 'Should reuse a newer assembly version another module loaded first' {
        $Other = New-TestAssembly -Directory (Join-Path $Script:Root 'other') -Name $Script:Name -Version '2.0.0.0' -FileVersion '2.0.0.0'
        $Own = New-TestAssembly -Directory (Join-Path $Script:Root 'own') -Name $Script:Name -Version '1.0.0.0' -FileVersion '1.0.0.0'
        [void][Reflection.Assembly]::LoadFrom($Other)

        { Add-ReflectionAssembly -Object $Own } | Should -Not -Throw

        $Loaded = Get-LoadedCopy -Name $Script:Name
        $Loaded.Count | Should -Be 1
        $Loaded[0].Location | Should -Be $Other
    }

    It 'Should reuse the identical file loaded from another folder' {
        $Other = New-TestAssembly -Directory (Join-Path $Script:Root 'other') -Name $Script:Name -Version '1.0.0.0' -FileVersion '1.0.0.0'
        $OwnFolder = Join-Path $Script:Root 'own'
        $null = New-Item -Path $OwnFolder -ItemType Directory -Force
        $Own = Join-Path $OwnFolder -ChildPath (Split-Path $Other -Leaf)
        Copy-Item -LiteralPath $Other -Destination $Own
        [void][Reflection.Assembly]::LoadFrom($Other)

        { Add-ReflectionAssembly -Object $Own } | Should -Not -Throw
        (Get-LoadedCopy -Name $Script:Name).Count | Should -Be 1
    }

    It 'Should not swallow a load failure any more' {
        $Bad = Join-Path $Script:AssemblyRoot -ChildPath ('{0}-bad.dll' -f $Script:Name)
        Set-Content -LiteralPath $Bad -Value 'not an assembly'

        { Add-ReflectionAssembly -Object $Bad } | Should -Throw
    }
}

Describe 'Add-ReflectionAssembly -Type LoadWithPartialName' -Tag 'Unit' {
    It 'Should still resolve an assembly by name' {
        { Add-ReflectionAssembly -Object 'System.Management.Automation' -Type LoadWithPartialName } | Should -Not -Throw
    }
}
