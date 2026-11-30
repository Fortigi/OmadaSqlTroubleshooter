BeforeAll {
    $ParentPath = Split-Path -Path $PSScriptRoot -Parent
    . (Join-Path $ParentPath -ChildPath "src\Lib\Functions\Private\Get-AssemblyFileVersion.ps1")
    . (Join-Path $PSScriptRoot -ChildPath 'AssemblyLoadTestAssembly.ps1')
}

Describe 'Get-AssemblyFileVersion' -Tag 'Unit' {
    It 'Should read the numeric file version of an assembly' {
        $Path = New-TestAssembly -Directory (Join-Path $TestDrive 'v') -Name (New-TestAssemblyName) -Version '18.0.0.0' -FileVersion '18.0.140.7'
        Get-AssemblyFileVersion -Path $Path | Should -Be ([version]'18.0.140.7')
    }

    It 'Should return nothing for <Case>' -ForEach @(
        @{ Case = 'an empty path (an assembly loaded from memory)'; Path = '' }
        @{ Case = 'a missing file'; Path = (Join-Path ([System.IO.Path]::GetTempPath()) 'does-not-exist-osqt.dll') }
    ) {
        Get-AssemblyFileVersion -Path $Path | Should -BeNullOrEmpty
    }

    It 'Should return nothing for a file without a version resource' {
        $Path = Join-Path $TestDrive 'plain.dll'
        Set-Content -LiteralPath $Path -Value 'no version resource'
        Get-AssemblyFileVersion -Path $Path | Should -BeNullOrEmpty
    }
}
