#Requires -Version 7.0

<#
.SYNOPSIS
    Replays one load order of a shared assembly in this (fresh) process, using each module's own
    loader code, and reports what the session ended up holding.

.DESCRIPTION
    Started by Invoke-SharedLoadScenario in build/SharedDependencyAlignment.ps1, once per scenario,
    in a new pwsh process: an assembly cannot be unloaded from the default load context, so every
    load order needs a session nobody has loaded anything into yet.

    Each step dot-sources the module's real loader files into its own dynamic module, so two modules
    that both define Add-ReflectionAssembly keep their own, exactly as they do when imported for real.
    The step's error, if any, is recorded rather than thrown: a step that fails is a finding, and the
    steps after it still say something about the order.

    The decision whether the outcome is acceptable is not made here; Test-SharedLoadScenarioResult
    makes it from the JSON this script writes.

.PARAMETER ScenarioPath
    JSON with Steps: Repository, Loader, StageRoot, AssemblyPath, AssemblyName, Files.

.PARAMETER ResultPath
    Where the JSON result is written: Steps (Repository, Error) and Loaded (Name, Version,
    FileVersion, Location, Sha256).
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ScenarioPath,

    [Parameter(Mandatory = $true)]
    [string]$ResultPath
)

$ErrorActionPreference = 'Stop'

$Scenario = Get-Content -LiteralPath $ScenarioPath -Raw | ConvertFrom-Json

$StepResult = foreach ($Step in @($Scenario.Steps)) {
    $LoaderError = $null
    try {
        switch ($Step.Loader) {
            'AddReflectionAssembly' {
                # OmadaSqlTroubleshooter and OmadaWeb.PS both load with their own Add-ReflectionAssembly.
                $Module = New-Module -Name ('Loader-{0}' -f $Step.Repository) -ArgumentList (, @($Step.Files)) -ScriptBlock {
                    param([string[]]$File)
                    foreach ($Item in $File) {
                        . $Item
                    }
                    Export-ModuleMember -Function 'Add-ReflectionAssembly'
                }
                & $Module { param($Path) Add-ReflectionAssembly -Object $Path } $Step.AssemblyPath
            }
            'OmadaSqlScriptDom' {
                # OmadaSql.PS resolves the file from its module root and reuses any ScriptDom already
                # loaded. Its logging is replaced by a no-op: it redacts and writes to Verbose, which
                # has no bearing on what gets loaded.
                $Module = New-Module -Name ('Loader-{0}' -f $Step.Repository) -ArgumentList @($Step.Files), $Step.StageRoot -ScriptBlock {
                    param([string[]]$File, [string]$ModuleRoot)
                    $Script:OmadaSqlModuleRoot = $ModuleRoot
                    function Write-OmadaSqlLog {
                        param([string]$Message)
                    }
                    foreach ($Item in $File) {
                        . $Item
                    }
                    Export-ModuleMember -Function 'Import-OmadaSqlScriptDom'
                }
                $null = & $Module { Import-OmadaSqlScriptDom }
            }
            default {
                throw ("Unknown loader '{0}' for {1}." -f $Step.Loader, $Step.Repository)
            }
        }
    }
    catch {
        $LoaderError = $_.Exception.Message
    }

    [PSCustomObject]@{
        Repository = $Step.Repository
        Error      = $LoaderError
    }
}

$AssemblyName = @($Scenario.Steps | ForEach-Object { $_.AssemblyName } | Sort-Object -Unique)
$Loaded = foreach ($Assembly in [System.AppDomain]::CurrentDomain.GetAssemblies()) {
    $Name = $Assembly.GetName()
    if ($Name.Name -notin $AssemblyName -or [string]::IsNullOrEmpty($Assembly.Location)) {
        continue
    }
    [PSCustomObject]@{
        Name        = $Name.Name
        Version     = $Name.Version.ToString()
        FileVersion = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($Assembly.Location).FileVersion
        Location    = $Assembly.Location
        Sha256      = (Get-FileHash -LiteralPath $Assembly.Location -Algorithm SHA256).Hash.ToLowerInvariant()
    }
}

ConvertTo-Json -InputObject @{ Steps = @($StepResult); Loaded = @($Loaded) } -Depth 4 | Set-Content -LiteralPath $ResultPath -Encoding utf8
