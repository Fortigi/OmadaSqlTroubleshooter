#Requires -Version 7.0

<#
.SYNOPSIS
    Checks that OmadaSqlTroubleshooter, OmadaWeb.PS and OmadaSql.PS pin every NuGet package they
    share at one version, and that every module runs on the file it pinned in every load order.

.DESCRIPTION
    Two checks, both against working trees of the three repositories:

      1. Pins. Every package that appears in more than one repository's dependency lock must be
         pinned at the same version everywhere.
      2. Load order. For every shared assembly, each order in which the modules can load it is
         replayed in a fresh pwsh process with the modules' own loader code and the exact files they
         pin (downloaded from nuget.org and verified against each repository's lock). Afterwards each
         module must be running on byte-for-byte the file it pinned.

    The second check is what proves the first one matters: with unequal pins, .NET silently hands
    the module that loads second whatever the first one loaded (see build/SharedDependencies.psd1).

    Runs on a schedule in .github/workflows/shared-dependency-alignment.yml against the main branch
    of each repository. Locally:

        ./build/Invoke-SharedDependencyAlignment.ps1 -OmadaWebPSRoot ../OmadaWeb.PS -OmadaSqlPSRoot ../OmadaSql.PS

.PARAMETER OmadaWebPSRoot
    Working tree of the OmadaWeb.PS repository.

.PARAMETER OmadaSqlPSRoot
    Working tree of the OmadaSql.PS repository.

.PARAMETER RepositoryRoot
    Working tree of this repository. Defaults to the one this script lives in.

.PARAMETER WorkingPath
    Download cache and scenario folders. Defaults to a folder under the temp directory.

.PARAMETER SkipLoadOrder
    Only compare the pins; no downloads, no child processes.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$OmadaWebPSRoot,

    [Parameter(Mandatory = $true)]
    [string]$OmadaSqlPSRoot,

    [Parameter(Mandatory = $false)]
    [string]$RepositoryRoot = (Join-Path $PSScriptRoot -ChildPath '..' | Convert-Path),

    [Parameter(Mandatory = $false)]
    [string]$WorkingPath = (Join-Path ([System.IO.Path]::GetTempPath()) -ChildPath 'SharedDependencyAlignment'),

    [Parameter(Mandatory = $false)]
    [switch]$SkipLoadOrder
)

$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot -ChildPath 'SharedDependencyAlignment.ps1')

$Setting = Get-SharedDependencySetting -Path (Join-Path $PSScriptRoot -ChildPath 'SharedDependencies.psd1')

$Root = @{
    'OmadaSqlTroubleshooter' = (Convert-Path -LiteralPath $RepositoryRoot)
    'OmadaWeb.PS'            = (Convert-Path -LiteralPath $OmadaWebPSRoot)
    'OmadaSql.PS'            = (Convert-Path -LiteralPath $OmadaSqlPSRoot)
}

$Lock = [ordered]@{}
foreach ($Repository in $Setting.Repositories) {
    if (-not $Root.ContainsKey($Repository.Name)) {
        throw ("build/SharedDependencies.psd1 lists '{0}', which this script has no working tree parameter for." -f $Repository.Name)
    }
    $LockFile = Join-Path $Root[$Repository.Name] -ChildPath $Repository.LockPath
    if (-not (Test-Path -LiteralPath $LockFile -PathType Leaf)) {
        throw ("No dependency lock for {0} at '{1}'." -f $Repository.Name, $LockFile)
    }
    $Lock[$Repository.Name] = Import-PowerShellDataFile -LiteralPath $LockFile
}

$Pin = @(Get-SharedPackagePin -Lock $Lock)

$Scenario = @()
$Finding = @()
if (-not $SkipLoadOrder) {
    $CachePath = Join-Path $WorkingPath -ChildPath 'packages'
    $Scenario = @(Get-SharedLoadScenario -Loader $Setting.Loaders)

    foreach ($Item in $Scenario) {
        foreach ($Step in $Item.Steps) {
            $Artifact = Get-LockArtifact -Lock $Lock[$Step.Repository] -PackageId $Step.PackageId -Repository $Step.Repository
            $StagedFile = Save-PinnedAssembly -Artifact $Artifact -AssemblySource $Step.AssemblySource -CachePath $CachePath
            $Step['StagedFile'] = $StagedFile
            $Step['ExpectedVersion'] = [string]$Artifact.Version
            $Step['ExpectedSha256'] = (Get-FileHash -LiteralPath $StagedFile -Algorithm SHA256).Hash.ToLowerInvariant()
        }
    }

    foreach ($Item in $Scenario) {
        "Replaying {0}" -f $Item.Name | Write-Host
        $Result = Invoke-SharedLoadScenario -Scenario $Item -RepositoryRoot $Root -WorkingPath $WorkingPath
        $Finding += @(Test-SharedLoadScenarioResult -Scenario $Item -Result $Result)
    }
}

$Report = Format-SharedDependencyReport -Pin $Pin -Scenario $Scenario -Finding $Finding
$Report | Write-Host
if (-not [string]::IsNullOrEmpty($env:GITHUB_STEP_SUMMARY)) {
    $Report | Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Encoding utf8
}

$Misaligned = @($Pin | Where-Object { -not $_.Aligned })
if ($Misaligned.Count -gt 0 -or $Finding.Count -gt 0) {
    Write-Error -Message ('{0} shared package(s) pinned at different versions and {1} load-order finding(s).' -f $Misaligned.Count, $Finding.Count) -ErrorAction 'Continue'
    exit 1
}

"All shared dependencies are aligned." | Write-Host
