BeforeAll {
    $ParentPath = Split-Path -Path $PSScriptRoot -Parent
    . (Join-Path $ParentPath -ChildPath "src\Lib\Functions\Private\Get-AssemblyFileName.ps1")
    . (Join-Path $PSScriptRoot -ChildPath 'AssemblyLoadTestAssembly.ps1')
}

Describe 'Get-AssemblyFileName' -Tag 'Unit' {
    It 'Should read the name and version of a file without loading it' {
        $Name = New-TestAssemblyName
        $Path = New-TestAssembly -Directory (Join-Path $TestDrive 'n') -Name $Name -Version '3.2.1.0' -FileVersion '3.2.1.0'

        $Identity = Get-AssemblyFileName -Path $Path

        $Identity.Name | Should -Be $Name
        $Identity.Version | Should -Be ([version]'3.2.1.0')
        @([System.AppDomain]::CurrentDomain.GetAssemblies() | Where-Object { $_.GetName().Name -eq $Name }).Count | Should -Be 0
    }
}
