#Requires -Version 7.0

# The cross-repository alignment check (build/Invoke-SharedDependencyAlignment.ps1) decides whether
# OmadaSqlTroubleshooter, OmadaWeb.PS and OmadaSql.PS can share a PowerShell session without one of
# them silently running on another's copy of an assembly. A mistake here fails OPEN - a misaligned
# pin or a substituted assembly reported as fine - so every decision is pinned against fixed input,
# without the network, child processes or loading an assembly. The scenario replay itself runs in
# .github/workflows/shared-dependency-alignment.yml against the other two repositories.

BeforeAll {
    $Script:ParentPath = Split-Path -Path $PSScriptRoot -Parent
    . (Join-Path -Path $Script:ParentPath -ChildPath 'build' -AdditionalChildPath 'SharedDependencyAlignment.ps1')
    $Script:SettingPath = Join-Path -Path $Script:ParentPath -ChildPath 'build' -AdditionalChildPath 'SharedDependencies.psd1'

    function New-Lock {
        param([hashtable]$Version)
        @{
            Artifacts = @($Version.Keys | ForEach-Object { @{ Id = $_; Version = $Version[$_] } })
        }
    }

    function New-Step {
        param([string]$Repository, [string]$Sha256 = 'aaaa', [string]$StagePath = 'Microsoft.Web.WebView2.Core.dll')
        @{
            Repository      = $Repository
            PackageId       = 'Microsoft.Web.WebView2'
            StagePath       = $StagePath
            ExpectedVersion = '1.0.1'
            ExpectedSha256  = $Sha256
        }
    }

    function New-Loaded {
        param([string]$Sha256 = 'aaaa', [string]$Name = 'Microsoft.Web.WebView2.Core')
        [PSCustomObject]@{ Name = $Name; Version = '1.0.1.0'; FileVersion = '1.0.1'; Location = '/x/{0}.dll' -f $Name; Sha256 = $Sha256 }
    }
}

Describe 'build/SharedDependencies.psd1' {
    BeforeAll {
        $Script:Setting = Get-SharedDependencySetting -Path $Script:SettingPath
    }

    It 'Should list this repository with a lock file that exists' {
        $Own = @($Script:Setting.Repositories | Where-Object { $_.Name -eq 'OmadaSqlTroubleshooter' })
        $Own.Count | Should -Be 1
        Join-Path $Script:ParentPath -ChildPath $Own[0].LockPath | Should -Exist
    }

    It 'Should name loader files of this repository that exist' {
        $Missing = foreach ($Loader in ($Script:Setting.Loaders | Where-Object { $_.Repository -eq 'OmadaSqlTroubleshooter' })) {
            foreach ($File in $Loader.Files) {
                if (-not (Test-Path -LiteralPath (Join-Path $Script:ParentPath -ChildPath $File) -PathType Leaf)) { $File }
            }
        }
        $Missing | Should -BeNullOrEmpty -Because 'a renamed loader would make the scenario replay fail for a reason unrelated to alignment'
    }

    It 'Should only name packages for this repository that its own lock pins' {
        $Lock = Import-PowerShellDataFile -LiteralPath (Join-Path $Script:ParentPath -ChildPath 'src/DependencyLock.psd1')
        foreach ($Loader in ($Script:Setting.Loaders | Where-Object { $_.Repository -eq 'OmadaSqlTroubleshooter' })) {
            { Get-LockArtifact -Lock $Lock -PackageId $Loader.PackageId -Repository $Loader.Repository } | Should -Not -Throw
        }
    }

    It 'Should cover every package this repository loads into the PowerShell session' {
        # Both packages this module downloads are loaded into the session, and both are pinned by a
        # sibling module too. Dropping one from the loaders would silently stop replaying its orders.
        $Packages = @($Script:Setting.Loaders | Where-Object { $_.Repository -eq 'OmadaSqlTroubleshooter' } | ForEach-Object { $_.PackageId })
        $Packages | Should -Contain 'Microsoft.Web.WebView2'
        $Packages | Should -Contain 'Microsoft.SqlServer.TransactSql.ScriptDom'
    }
}

Describe 'Get-SharedDependencySetting' {
    It 'Should reject a policy with no loaders' {
        $Path = Join-Path $TestDrive -ChildPath 'NoLoaders.psd1'
        "@{ Repositories = @(@{ Name = 'A'; LockPath = 'a.psd1' }); Loaders = @() }" | Set-Content -LiteralPath $Path
        { Get-SharedDependencySetting -Path $Path } | Should -Throw -ExpectedMessage '*declares no Loaders*'
    }

    It 'Should reject a policy with no repositories' {
        $Path = Join-Path $TestDrive -ChildPath 'NoRepositories.psd1'
        "@{ Loaders = @(@{ Repository = 'A' }) }" | Set-Content -LiteralPath $Path
        { Get-SharedDependencySetting -Path $Path } | Should -Throw -ExpectedMessage '*declares no Repositories*'
    }

    It 'Should reject a loader without a required field' {
        $Path = Join-Path $TestDrive -ChildPath 'MissingField.psd1'
        "@{ Repositories = @(@{ Name = 'A'; LockPath = 'a.psd1' }); Loaders = @(@{ Repository = 'A'; PackageId = 'P'; AssemblySource = 's'; StagePath = 's'; Loader = 'L' }) }" | Set-Content -LiteralPath $Path
        { Get-SharedDependencySetting -Path $Path } | Should -Throw -ExpectedMessage '*has no Files*'
    }

    It 'Should reject a loader for a repository that is not listed' {
        $Path = Join-Path $TestDrive -ChildPath 'UnknownRepository.psd1'
        "@{ Repositories = @(@{ Name = 'A'; LockPath = 'a.psd1' }); Loaders = @(@{ Repository = 'B'; PackageId = 'P'; AssemblySource = 's'; StagePath = 's'; Loader = 'L'; Files = @('f') }) }" | Set-Content -LiteralPath $Path
        { Get-SharedDependencySetting -Path $Path } | Should -Throw -ExpectedMessage "*names repository 'B'*"
    }
}

Describe 'Get-SharedPackagePin' {
    It 'Should report a package pinned at one version everywhere as aligned' {
        $Pin = @(Get-SharedPackagePin -Lock ([ordered]@{
                    A = New-Lock @{ 'Shared' = '1.0.0' }
                    B = New-Lock @{ 'Shared' = '1.0.0' }
                }))
        $Pin.Count | Should -Be 1
        $Pin[0].PackageId | Should -Be 'Shared'
        $Pin[0].Aligned | Should -BeTrue
        @($Pin[0].Pins).Count | Should -Be 2
    }

    It 'Should report a package pinned at different versions as not aligned, with every pin' {
        $Pin = @(Get-SharedPackagePin -Lock ([ordered]@{
                    A = New-Lock @{ 'Shared' = '1.0.0' }
                    B = New-Lock @{ 'Shared' = '1.0.1' }
                }))
        $Pin[0].Aligned | Should -BeFalse
        ($Pin[0].Pins | Where-Object { $_.Repository -eq 'B' }).Version | Should -Be '1.0.1'
        ($Pin[0].Pins | Where-Object { $_.Repository -eq 'A' }).Version | Should -Be '1.0.0'
    }

    It 'Should leave out a package only one repository pins' {
        $Pin = @(Get-SharedPackagePin -Lock ([ordered]@{
                    A = New-Lock @{ 'OnlyA' = '1.0.0'; 'Shared' = '2.0.0' }
                    B = New-Lock @{ 'OnlyB' = '1.0.0'; 'Shared' = '2.0.0' }
                }))
        @($Pin.PackageId) | Should -Be @('Shared')
    }

    It 'Should find a package shared by two of three repositories' {
        $Pin = @(Get-SharedPackagePin -Lock ([ordered]@{
                    A = New-Lock @{ 'P' = '1.0.0' }
                    B = New-Lock @{ 'Q' = '1.0.0' }
                    C = New-Lock @{ 'P' = '1.0.0' }
                }))
        @($Pin.PackageId) | Should -Be @('P')
        @($Pin[0].Pins.Repository) | Should -Be @('A', 'C')
    }

    It 'Should return nothing when no package is shared' {
        @(Get-SharedPackagePin -Lock ([ordered]@{ A = New-Lock @{ 'P' = '1' }; B = New-Lock @{ 'Q' = '1' } })).Count | Should -Be 0
    }
}

Describe 'Get-Permutation' {
    It 'Should return a single ordering for one element' {
        $Result = @(Get-Permutation -InputObject @('a'))
        $Result.Count | Should -Be 1
        $Result[0] | Should -Be @('a')
    }

    It 'Should return both orderings for two elements' {
        $Result = @(Get-Permutation -InputObject @('a', 'b'))
        $Result.Count | Should -Be 2
        ($Result | ForEach-Object { $_ -join '' }) | Should -Be @('ab', 'ba')
    }

    It 'Should return six distinct orderings for three elements' {
        $Result = @(Get-Permutation -InputObject @('a', 'b', 'c'))
        $Joined = @($Result | ForEach-Object { $_ -join '' })
        $Joined.Count | Should -Be 6
        @($Joined | Sort-Object -Unique).Count | Should -Be 6
    }
}

Describe 'Get-SharedLoadScenario' {
    It 'Should replay a package loaded by two modules in both orders' {
        $Scenario = @(Get-SharedLoadScenario -Loader @(
                @{ Repository = 'A'; PackageId = 'P' }
                @{ Repository = 'B'; PackageId = 'P' }
            ))
        $Scenario.Count | Should -Be 2
        @($Scenario.Name) | Should -Be @('P: A then B', 'P: B then A')
        @($Scenario[1].Steps.Repository) | Should -Be @('B', 'A')
    }

    It 'Should not replay a package only one module loads' {
        $Scenario = @(Get-SharedLoadScenario -Loader @(
                @{ Repository = 'A'; PackageId = 'P' }
                @{ Repository = 'A'; PackageId = 'Q' }
                @{ Repository = 'B'; PackageId = 'Q' }
            ))
        @($Scenario.PackageId | Sort-Object -Unique) | Should -Be @('Q')
    }

    It 'Should produce both orders of both shared packages from the real policy' {
        $Setting = Get-SharedDependencySetting -Path $Script:SettingPath
        $Scenario = @(Get-SharedLoadScenario -Loader $Setting.Loaders)
        $Scenario.Count | Should -Be 4
        foreach ($PackageId in @('Microsoft.Web.WebView2', 'Microsoft.SqlServer.TransactSql.ScriptDom')) {
            $First = @($Scenario | Where-Object { $_.PackageId -eq $PackageId } | ForEach-Object { $_.Steps[0].Repository })
            $First.Count | Should -Be 2
            @($First | Sort-Object -Unique).Count | Should -Be 2 -Because "each module that loads $PackageId must be replayed loading it first"
        }
    }
}

Describe 'Test-SharedLoadScenarioResult' {
    BeforeAll {
        $Script:Scenario = [PSCustomObject]@{
            Name      = 'P: A then B'
            PackageId = 'Microsoft.Web.WebView2'
            Steps     = @((New-Step -Repository 'A' -Sha256 'aaaa'), (New-Step -Repository 'B' -Sha256 'aaaa'))
        }
    }

    It 'Should find nothing when every module runs on the file it pinned' {
        $Result = [PSCustomObject]@{
            Steps  = @([PSCustomObject]@{ Repository = 'A'; Error = $null }, [PSCustomObject]@{ Repository = 'B'; Error = $null })
            Loaded = @(New-Loaded -Sha256 'aaaa')
        }
        @(Test-SharedLoadScenarioResult -Scenario $Script:Scenario -Result $Result).Count | Should -Be 0
    }

    It 'Should report the module that runs on a file it did not pin, without an error' {
        # The failure this check exists for: B pins a newer file, A loaded first, and .NET hands B
        # the older assembly without raising anything.
        $Scenario = [PSCustomObject]@{
            Name      = 'P: A then B'
            PackageId = 'Microsoft.Web.WebView2'
            Steps     = @((New-Step -Repository 'A' -Sha256 'aaaa'), (New-Step -Repository 'B' -Sha256 'bbbb'))
        }
        $Result = [PSCustomObject]@{
            Steps  = @([PSCustomObject]@{ Repository = 'A'; Error = $null }, [PSCustomObject]@{ Repository = 'B'; Error = $null })
            Loaded = @(New-Loaded -Sha256 'aaaa')
        }
        $Finding = @(Test-SharedLoadScenarioResult -Scenario $Scenario -Result $Result)
        $Finding.Count | Should -Be 1
        $Finding[0].Repository | Should -Be 'B'
        $Finding[0].Kind | Should -Be 'Substituted'
        $Finding[0].Scenario | Should -Be 'P: A then B'
        $Finding[0].Message | Should -BeLike '*B pins Microsoft.Web.WebView2.Core 1.0.1*/x/Microsoft.Web.WebView2.Core.dll*'
    }

    It 'Should report a loader that failed, and not also as substituted' {
        $Result = [PSCustomObject]@{
            Steps  = @([PSCustomObject]@{ Repository = 'A'; Error = $null }, [PSCustomObject]@{ Repository = 'B'; Error = 'older version is loaded' })
            Loaded = @(New-Loaded -Sha256 'aaaa')
        }
        $Finding = @(Test-SharedLoadScenarioResult -Scenario $Script:Scenario -Result $Result)
        $Finding.Count | Should -Be 1
        $Finding[0].Kind | Should -Be 'LoadFailed'
        $Finding[0].Repository | Should -Be 'B'
        $Finding[0].Message | Should -BeLike '*older version is loaded*'
    }

    It 'Should report a step after which nothing by that name is loaded' {
        $Result = [PSCustomObject]@{
            Steps  = @([PSCustomObject]@{ Repository = 'A'; Error = $null }, [PSCustomObject]@{ Repository = 'B'; Error = $null })
            Loaded = @(New-Loaded -Sha256 'aaaa' -Name 'Something.Else')
        }
        $Finding = @(Test-SharedLoadScenarioResult -Scenario $Script:Scenario -Result $Result)
        $Finding.Count | Should -Be 2
        @($Finding.Kind | Sort-Object -Unique) | Should -Be @('Missing')
    }

    It 'Should match the assembly name from a staged path in a subfolder' {
        $Scenario = [PSCustomObject]@{
            Name      = 'S'
            PackageId = 'Microsoft.SqlServer.TransactSql.ScriptDom'
            Steps     = @(New-Step -Repository 'A' -Sha256 'cccc' -StagePath 'lib/net8.0/Microsoft.SqlServer.TransactSql.ScriptDom.dll')
        }
        $Result = [PSCustomObject]@{
            Steps  = @([PSCustomObject]@{ Repository = 'A'; Error = $null })
            Loaded = @(New-Loaded -Sha256 'cccc' -Name 'Microsoft.SqlServer.TransactSql.ScriptDom')
        }
        @(Test-SharedLoadScenarioResult -Scenario $Scenario -Result $Result).Count | Should -Be 0
    }
}

Describe 'Assert-NuGetPackageUrl' {
    It 'Should accept the official feed over https' {
        { Assert-NuGetPackageUrl -Url 'https://api.nuget.org/v3-flatcontainer/p/1.0.0/p.1.0.0.nupkg' } | Should -Not -Throw
    }

    It 'Should refuse <Url>' -ForEach @(
        @{ Url = 'http://api.nuget.org/v3-flatcontainer/p/1.0.0/p.1.0.0.nupkg' }
        @{ Url = 'https://api.nuget.org.example.com/p.nupkg' }
        @{ Url = 'https://example.com/api.nuget.org/p.nupkg' }
        @{ Url = 'file:///C:/temp/p.nupkg' }
        @{ Url = 'v3-flatcontainer/p.nupkg' }
    ) {
        { Assert-NuGetPackageUrl -Url $Url } | Should -Throw -ExpectedMessage '*only https://api.nuget.org/ is allowed*'
    }
}

Describe 'Get-LockArtifact' {
    It 'Should return the one entry for the package' {
        $Lock = @{ Artifacts = @(@{ Id = 'P'; Version = '1' }, @{ Id = 'Q'; Version = '2' }) }
        (Get-LockArtifact -Lock $Lock -PackageId 'Q' -Repository 'A').Version | Should -Be '2'
    }

    It 'Should throw when the package is not pinned' {
        { Get-LockArtifact -Lock @{ Artifacts = @(@{ Id = 'P' }) } -PackageId 'Q' -Repository 'A' } | Should -Throw -ExpectedMessage "*A has 0 lock entries for 'Q'*"
    }

    It 'Should throw when the package is pinned twice' {
        { Get-LockArtifact -Lock @{ Artifacts = @(@{ Id = 'P' }, @{ Id = 'P' }) } -PackageId 'P' -Repository 'A' } | Should -Throw -ExpectedMessage "*A has 2 lock entries for 'P'*"
    }
}

Describe 'Format-SharedDependencyReport' {
    It 'Should have no findings section when everything is aligned' {
        $Pin = @([PSCustomObject]@{ PackageId = 'P'; Aligned = $true; Pins = @([PSCustomObject]@{ Repository = 'A'; Version = '1' }) })
        $Scenario = @([PSCustomObject]@{ Name = 'P: A then B' })
        $Report = Format-SharedDependencyReport -Pin $Pin -Scenario $Scenario -Finding @()
        $Report | Should -Match ([regex]::Escape('| `P` | A 1 | yes |'))
        $Report | Should -BeLike '*| P: A then B | ok |*'
        $Report | Should -Not -BeLike '*### Findings*'
    }

    It 'Should list a misaligned package and every finding' {
        $Pin = @([PSCustomObject]@{ PackageId = 'P'; Aligned = $false; Pins = @([PSCustomObject]@{ Repository = 'A'; Version = '1' }, [PSCustomObject]@{ Repository = 'B'; Version = '2' }) })
        $Scenario = @([PSCustomObject]@{ Name = 'P: A then B' })
        $Finding = @([PSCustomObject]@{ Scenario = 'P: A then B'; Repository = 'B'; Kind = 'Substituted'; Message = 'B runs on A' })
        $Report = Format-SharedDependencyReport -Pin $Pin -Scenario $Scenario -Finding $Finding
        $Report | Should -Match ([regex]::Escape('| `P` | A 1<br>B 2 | **no** |'))
        $Report | Should -BeLike '*| P: A then B | **1 finding(s)** |*'
        $Report | Should -BeLike '*### Findings*'
        $Report | Should -BeLike '*pinned at different versions: A 1, B 2*'
        $Report | Should -BeLike '*P: A then B (Substituted): B runs on A*'
    }
}
