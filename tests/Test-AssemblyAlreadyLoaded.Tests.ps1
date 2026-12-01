# The decision Add-ReflectionAssembly makes before it loads anything, with the identities mocked so
# every combination is reachable without real assemblies. Versions are invented; only their order matters.

BeforeAll {
    $ParentPath = Split-Path -Path $PSScriptRoot -Parent
    foreach ($Function in @('Test-AssemblyAlreadyLoaded', 'Resolve-AssemblyLoadAction', 'Get-AssemblyFileName', 'Get-LoadedAssembly', 'Get-AssemblyFileVersion')) {
        . (Join-Path $ParentPath -ChildPath ("src\Lib\Functions\Private\{0}.ps1" -f $Function))
    }

    $Script:File = Join-Path $TestDrive 'Microsoft.Web.WebView2.Core.dll'
    Set-Content -Path $Script:File -Value 'stand-in; its identity comes from the mocks'
    $Script:OtherLocation = 'C:\Other\Microsoft.Web.WebView2.Core.dll'

    function New-LoadedStandIn {
        param([string]$Version)
        $StandIn = [PSCustomObject]@{ Location = $Script:OtherLocation; Version = $Version }
        $StandIn | Add-Member -MemberType ScriptMethod -Name GetName -Value { [System.Reflection.AssemblyName]::new(('Microsoft.Web.WebView2.Core, Version={0}' -f $this.Version)) }
        $StandIn
    }
}

Describe 'Test-AssemblyAlreadyLoaded' -Tag 'Unit' {
    BeforeEach {
        Mock Get-AssemblyFileName { [System.Reflection.AssemblyName]::new('Microsoft.Web.WebView2.Core, Version=1.0.2000.0') }
        Mock Get-AssemblyFileVersion { [version]'1.0.2000.0' } -ParameterFilter { $Path -eq $Script:File }
        Mock Get-AssemblyFileVersion { [version]'1.0.2000.0' } -ParameterFilter { $Path -eq $Script:OtherLocation }
    }

    It 'Should leave a name that is not a file to LoadFrom' {
        Test-AssemblyAlreadyLoaded -Path 'System.Drawing' | Should -BeFalse
        Should -Invoke Get-AssemblyFileName -Times 0 -Exactly
    }

    It 'Should load the file when nothing by that name is loaded' {
        Mock Get-LoadedAssembly { }
        Test-AssemblyAlreadyLoaded -Path $Script:File | Should -BeFalse
        Should -Invoke Get-LoadedAssembly -Times 1 -Exactly -ParameterFilter { $Name -eq 'Microsoft.Web.WebView2.Core' }
    }

    It 'Should skip loading when the same version is loaded' {
        Mock Get-LoadedAssembly { New-LoadedStandIn -Version '1.0.2000.0' }
        Test-AssemblyAlreadyLoaded -Path $Script:File | Should -BeTrue
    }

    It 'Should skip loading when a newer version is loaded' {
        Mock Get-LoadedAssembly { New-LoadedStandIn -Version '1.0.3000.0' }
        Test-AssemblyAlreadyLoaded -Path $Script:File | Should -BeTrue
    }

    It 'Should throw, naming the loaded copy, when an older version is loaded' {
        Mock Get-LoadedAssembly { New-LoadedStandIn -Version '1.0.1000.0' }
        { Test-AssemblyAlreadyLoaded -Path $Script:File } | Should -Throw -ExpectedMessage "*'Microsoft.Web.WebView2.Core' 1.0.1000.0 (file 1.0.2000.0) is already loaded*from 'C:\Other\Microsoft.Web.WebView2.Core.dll'*older than the 1.0.2000.0 (file 1.0.2000.0)*"
    }

    It 'Should pass both file versions to the rule' {
        Mock Get-LoadedAssembly { New-LoadedStandIn -Version '1.0.2000.0' }
        Mock Get-AssemblyFileVersion { [version]'1.0.1999.0' } -ParameterFilter { $Path -eq $Script:OtherLocation }
        { Test-AssemblyAlreadyLoaded -Path $Script:File } | Should -Throw -ExpectedMessage '*(file 1.0.1999.0) is already loaded*'
    }
}
