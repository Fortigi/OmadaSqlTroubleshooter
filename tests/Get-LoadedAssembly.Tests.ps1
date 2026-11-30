BeforeAll {
    $ParentPath = Split-Path -Path $PSScriptRoot -Parent
    . (Join-Path $ParentPath -ChildPath "src\Lib\Functions\Private\Get-LoadedAssembly.ps1")
}

Describe 'Get-LoadedAssembly' -Tag 'Unit' {
    It 'Should return the loaded assembly with that simple name' {
        $Assembly = Get-LoadedAssembly -Name 'System.Management.Automation'
        @($Assembly).Count | Should -Be 1
        $Assembly.GetName().Name | Should -Be 'System.Management.Automation'
    }

    It 'Should match the simple name exactly, not as a prefix' {
        Get-LoadedAssembly -Name 'System.Management' | Where-Object { $_.GetName().Name -ne 'System.Management' } | Should -BeNullOrEmpty
    }

    It 'Should return nothing for a name that is not loaded' {
        Get-LoadedAssembly -Name ('NotLoaded_{0}' -f [guid]::NewGuid().ToString('N')) | Should -BeNullOrEmpty
    }
}
