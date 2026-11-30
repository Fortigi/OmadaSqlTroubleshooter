<#
    Policy for the cross-repository dependency alignment check (build/Invoke-SharedDependencyAlignment.ps1).

    OmadaSqlTroubleshooter, OmadaWeb.PS and OmadaSql.PS each pin and load their own copy of some
    NuGet packages, and all three can end up in one PowerShell 7 session: OmadaSqlTroubleshooter
    imports OmadaWeb.PS itself, and a user can import OmadaSql.PS next to it. .NET then holds exactly
    one copy of each assembly name, and which copy that is depends on which module loaded first:

      - A module that asks for a NEWER version than the one already loaded gets no error at all:
        Assembly.LoadFrom silently hands back the older, already-loaded assembly.
      - A module that asks for an OLDER version than the one already loaded gets "Assembly with same
        name is already loaded".
      - ScriptDom keeps assembly version 18.0.0.0 across every 180.x package, so two different
        package versions are indistinguishable to the loader: whichever loads first wins, silently.

    The only state in which load order does not matter is the one where every module pins the same
    package version. This file says where each repository keeps its pins and how each module loads
    the shared assemblies, so the check can verify both.

    Repositories
      Name      - the repository and module name
      LockPath  - its dependency lock, relative to the repository root. Every lock uses the same
                  shape: Artifacts = @( @{ Id; Version; Url; Sha256; ... } ).

    A package is shared when its Id appears in more than one lock. That is derived, not listed here,
    so a package one repository starts pinning later is covered without touching this file.

    Loaders - how each module loads a shared assembly in PowerShell 7, replayed in both orders in a
    fresh pwsh process per scenario (build/Invoke-SharedAssemblyLoadScenario.ps1):
      Repository     - the module doing the loading
      PackageId      - the lock entry (Id) the assembly comes from, in that module's own lock
      AssemblySource - the file inside the .nupkg the module loads on PowerShell 7
      StagePath      - where the module expects that file, relative to the folder the harness stages
                       it in (OmadaSql.PS resolves it from its module root, the others take a path)
      Loader         - which real loader code is replayed; see the switch in the harness
      Files          - the module's own source files that make up that loader, relative to the
                       repository root. They are dot-sourced as they are, in an isolated dynamic
                       module per step, so the scenario exercises the real loading code rather than
                       a copy of it.
#>
@{
    Repositories = @(
        @{
            Name     = 'OmadaSqlTroubleshooter'
            LockPath = 'src/DependencyLock.psd1'
        }
        @{
            Name     = 'OmadaWeb.PS'
            LockPath = 'OmadaWeb.PS/DependencyLock.psd1'
        }
        @{
            Name     = 'OmadaSql.PS'
            LockPath = 'Build/DependencyLock.psd1'
        }
    )

    Loaders      = @(
        @{
            Repository     = 'OmadaSqlTroubleshooter'
            PackageId      = 'Microsoft.Web.WebView2'
            AssemblySource = 'lib_manual/netcoreapp3.0/Microsoft.Web.WebView2.Core.dll'
            StagePath      = 'Microsoft.Web.WebView2.Core.dll'
            Loader         = 'AddReflectionAssembly'
            Files          = @(
                'src/Lib/Functions/Private/Add-ReflectionAssembly.ps1'
                'src/Lib/Functions/Private/Test-AssemblyAlreadyLoaded.ps1'
                'src/Lib/Functions/Private/Resolve-AssemblyLoadAction.ps1'
                'src/Lib/Functions/Private/Get-AssemblyFileName.ps1'
                'src/Lib/Functions/Private/Get-LoadedAssembly.ps1'
                'src/Lib/Functions/Private/Get-AssemblyFileVersion.ps1'
            )
        }
        @{
            Repository     = 'OmadaWeb.PS'
            PackageId      = 'Microsoft.Web.WebView2'
            AssemblySource = 'lib_manual/netcoreapp3.0/Microsoft.Web.WebView2.Core.dll'
            StagePath      = 'Microsoft.Web.WebView2.Core.dll'
            Loader         = 'AddReflectionAssembly'
            Files          = @(
                'OmadaWeb.PS/Private/Add-ReflectionAssembly.ps1'
                'OmadaWeb.PS/Private/Get-AssemblyFileName.ps1'
                'OmadaWeb.PS/Private/Get-LoadedAssembly.ps1'
                'OmadaWeb.PS/Private/Resolve-AssemblyLoadAction.ps1'
            )
        }
        @{
            Repository     = 'OmadaSqlTroubleshooter'
            PackageId      = 'Microsoft.SqlServer.TransactSql.ScriptDom'
            AssemblySource = 'lib/net8.0/Microsoft.SqlServer.TransactSql.ScriptDom.dll'
            StagePath      = 'Microsoft.SqlServer.TransactSql.ScriptDom.dll'
            Loader         = 'AddReflectionAssembly'
            Files          = @(
                'src/Lib/Functions/Private/Add-ReflectionAssembly.ps1'
                'src/Lib/Functions/Private/Test-AssemblyAlreadyLoaded.ps1'
                'src/Lib/Functions/Private/Resolve-AssemblyLoadAction.ps1'
                'src/Lib/Functions/Private/Get-AssemblyFileName.ps1'
                'src/Lib/Functions/Private/Get-LoadedAssembly.ps1'
                'src/Lib/Functions/Private/Get-AssemblyFileVersion.ps1'
            )
        }
        @{
            Repository     = 'OmadaSql.PS'
            PackageId      = 'Microsoft.SqlServer.TransactSql.ScriptDom'
            AssemblySource = 'lib/net8.0/Microsoft.SqlServer.TransactSql.ScriptDom.dll'
            StagePath      = 'lib/net8.0/Microsoft.SqlServer.TransactSql.ScriptDom.dll'
            Loader         = 'OmadaSqlScriptDom'
            Files          = @(
                'OmadaSql.PS/Private/Import-OmadaSqlScriptDom.ps1'
                'OmadaSql.PS/Private/New-OmadaSqlErrorRecord.ps1'
            )
        }
    )
}
