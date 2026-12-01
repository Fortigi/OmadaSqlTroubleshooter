#Requires -Version 7.0

<#
.SYNOPSIS
    Functions behind build/Invoke-SharedDependencyAlignment.ps1: is every NuGet package that
    OmadaSqlTroubleshooter, OmadaWeb.PS and OmadaSql.PS share pinned at one version, and does every
    module end up running on the bits it pinned, whichever module loads first?

.DESCRIPTION
    Dot-source this file. The decisions (which packages are shared, which load orders to replay,
    whether a replayed scenario is acceptable) are pure functions so tests/SharedDependencyAlignment.Tests.ps1
    pins them without touching the network or loading an assembly. Downloading, staging and running a
    scenario in a child pwsh process are kept in separate functions at the bottom.

    The policy - where each repository keeps its lock and how each module loads each shared assembly -
    is build/SharedDependencies.psd1. Its header explains why alignment is the only safe state.
#>

function Get-SharedDependencySetting {
    <#
    .SYNOPSIS
        Reads build/SharedDependencies.psd1 and validates its shape.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    $Setting = Import-PowerShellDataFile -LiteralPath $Path

    foreach ($Key in @('Repositories', 'Loaders')) {
        if (-not $Setting.ContainsKey($Key) -or @($Setting[$Key]).Count -eq 0) {
            throw ("'{0}' declares no {1}." -f $Path, $Key)
        }
    }

    $RepositoryName = @($Setting.Repositories | ForEach-Object { $_.Name })
    foreach ($Loader in $Setting.Loaders) {
        foreach ($Field in @('Repository', 'PackageId', 'AssemblySource', 'StagePath', 'Loader', 'Files')) {
            if (-not $Loader.ContainsKey($Field)) {
                throw ("A loader in '{0}' has no {1}." -f $Path, $Field)
            }
        }
        if ($Loader.Repository -notin $RepositoryName) {
            throw ("The loader for '{0}' names repository '{1}', which is not listed under Repositories in '{2}'." -f $Loader.PackageId, $Loader.Repository, $Path)
        }
    }

    return $Setting
}

function Get-SharedPackagePin {
    <#
    .SYNOPSIS
        Every package pinned by more than one repository, with the version each one pins. Pure.

    .PARAMETER Lock
        Repository name -> the parsed lock file (a hashtable with an Artifacts array).

    .OUTPUTS
        One object per shared package: PackageId, Aligned ([bool]) and Pins (Repository, Version),
        sorted by PackageId.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory = $true)]
        [System.Collections.IDictionary]$Lock
    )

    $PinsByPackage = [ordered]@{}
    foreach ($Repository in ($Lock.Keys | Sort-Object)) {
        foreach ($Artifact in @($Lock[$Repository].Artifacts)) {
            if (-not $PinsByPackage.Contains($Artifact.Id)) {
                $PinsByPackage[$Artifact.Id] = [System.Collections.Generic.List[object]]::new()
            }
            $PinsByPackage[$Artifact.Id].Add([PSCustomObject]@{
                    Repository = $Repository
                    Version    = [string]$Artifact.Version
                })
        }
    }

    foreach ($PackageId in ($PinsByPackage.Keys | Sort-Object)) {
        $Pins = @($PinsByPackage[$PackageId])
        $RepositoryCount = @($Pins.Repository | Sort-Object -Unique).Count
        if ($RepositoryCount -lt 2) {
            continue
        }
        [PSCustomObject]@{
            PackageId = $PackageId
            Aligned   = (@($Pins.Version | Sort-Object -Unique).Count -eq 1)
            Pins      = $Pins
        }
    }
}

function Get-SharedLoadScenario {
    <#
    .SYNOPSIS
        Every load order worth replaying: for each package, each permutation of the modules that
        load it. Pure.

    .DESCRIPTION
        A package loaded by one module only has nothing to collide with and yields no scenario.

    .OUTPUTS
        One object per scenario: Name, PackageId and Steps (the loader entries, in load order).
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory = $true)]
        [object[]]$Loader
    )

    $Groups = $Loader | Group-Object -Property { $_.PackageId } | Sort-Object -Property Name
    foreach ($Group in $Groups) {
        $Members = @($Group.Group)
        if ($Members.Count -lt 2) {
            continue
        }
        foreach ($Order in @(Get-Permutation -InputObject $Members)) {
            [PSCustomObject]@{
                Name      = '{0}: {1}' -f $Group.Name, (($Order | ForEach-Object { $_.Repository }) -join ' then ')
                PackageId = $Group.Name
                Steps     = @($Order)
            }
        }
    }
}

function Get-Permutation {
    <#
    .SYNOPSIS
        Every ordering of the input, each as an array. Pure.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$InputObject
    )

    if ($InputObject.Count -le 1) {
        return , @($InputObject)
    }

    for ($Index = 0; $Index -lt $InputObject.Count; $Index++) {
        $Head = $InputObject[$Index]
        $Rest = @(for ($Other = 0; $Other -lt $InputObject.Count; $Other++) {
                if ($Other -ne $Index) { $InputObject[$Other] }
            })
        foreach ($Tail in @(Get-Permutation -InputObject $Rest)) {
            , (@($Head) + @($Tail))
        }
    }
}

function Test-SharedLoadScenarioResult {
    <#
    .SYNOPSIS
        Turns what a replayed scenario observed into findings. Pure.

    .DESCRIPTION
        The requirement is that every module runs on exactly the file it pinned. For each step that
        means: the loader did not fail, and the assembly the session holds under that name afterwards
        is byte-identical (SHA-256) to the file the step's module pinned. Comparing bytes rather
        than assembly versions matters for ScriptDom, whose assembly version does not change between
        package versions.

    .PARAMETER Scenario
        The scenario as produced by Get-SharedLoadScenario, with each step's ExpectedSha256 and
        ExpectedVersion filled in.

    .PARAMETER Result
        What the harness reported: Steps (Repository, Error) in load order, and Loaded (Name,
        Version, FileVersion, Location, Sha256) for every assembly by the scenario's names.

    .OUTPUTS
        One finding per failed step: Scenario, Repository, Kind (LoadFailed, Missing, Substituted)
        and Message. Nothing when the scenario is fine.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory = $true)]
        [PSCustomObject]$Scenario,

        [Parameter(Mandatory = $true)]
        [PSCustomObject]$Result
    )

    for ($Index = 0; $Index -lt $Scenario.Steps.Count; $Index++) {
        $Step = $Scenario.Steps[$Index]
        $Observed = @($Result.Steps)[$Index]
        $AssemblyName = [System.IO.Path]::GetFileNameWithoutExtension($Step.StagePath)

        if (-not [string]::IsNullOrEmpty($Observed.Error)) {
            [PSCustomObject]@{
                Scenario   = $Scenario.Name
                Repository = $Step.Repository
                Kind       = 'LoadFailed'
                Message    = "{0} could not load '{1}' {2}: {3}" -f $Step.Repository, $AssemblyName, $Step.ExpectedVersion, $Observed.Error
            }
            continue
        }

        $Loaded = @($Result.Loaded | Where-Object { $_.Name -eq $AssemblyName })
        if ($Loaded.Count -eq 0) {
            [PSCustomObject]@{
                Scenario   = $Scenario.Name
                Repository = $Step.Repository
                Kind       = 'Missing'
                Message    = "{0} reported no error, but no '{1}' is loaded in the session afterwards." -f $Step.Repository, $AssemblyName
            }
            continue
        }

        $Matching = @($Loaded | Where-Object { $_.Sha256 -eq $Step.ExpectedSha256 })
        if ($Matching.Count -eq 0) {
            $Actual = $Loaded[0]
            [PSCustomObject]@{
                Scenario   = $Scenario.Name
                Repository = $Step.Repository
                Kind       = 'Substituted'
                Message    = "{0} pins {1} {2}, but the session runs '{1}' file version {3} from '{4}' without any error. The module is running on bits it did not pin." -f $Step.Repository, $AssemblyName, $Step.ExpectedVersion, $Actual.FileVersion, $Actual.Location
            }
        }
    }
}

function Assert-NuGetPackageUrl {
    <#
    .SYNOPSIS
        Throws unless the URL is an https URL on api.nuget.org. Pure.

    .DESCRIPTION
        The URLs come from three repositories' lock files. The check downloads them on a CI runner,
        so a lock that points anywhere but the official feed is refused rather than fetched.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Url
    )

    $Uri = $null
    if (-not [System.Uri]::TryCreate($Url, [System.UriKind]::Absolute, [ref]$Uri) -or $Uri.Scheme -ne 'https' -or $Uri.Host -ne 'api.nuget.org') {
        throw ("Refusing to download '{0}': only https://api.nuget.org/ is allowed." -f $Url)
    }
}

function Get-LockArtifact {
    <#
    .SYNOPSIS
        The entry for one package in a parsed lock file; throws when it is absent. Pure.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Lock,

        [Parameter(Mandatory = $true)]
        [string]$PackageId,

        [Parameter(Mandatory = $true)]
        [string]$Repository
    )

    $Artifact = @($Lock.Artifacts | Where-Object { $_.Id -eq $PackageId })
    if ($Artifact.Count -ne 1) {
        throw ("{0} has {1} lock entries for '{2}'; expected exactly one." -f $Repository, $Artifact.Count, $PackageId)
    }
    return $Artifact[0]
}

function Save-PinnedAssembly {
    <#
    .SYNOPSIS
        Downloads a pinned package once, verifies it against the lock, and extracts one file from it.

    .OUTPUTS
        [string] The path of the extracted file.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Artifact,

        [Parameter(Mandatory = $true)]
        [string]$AssemblySource,

        [Parameter(Mandatory = $true)]
        [string]$CachePath
    )

    Assert-NuGetPackageUrl -Url $Artifact.Url

    $PackageFolder = Join-Path $CachePath -ChildPath ('{0}.{1}' -f $Artifact.Id, $Artifact.Version)
    $PackagePath = Join-Path $PackageFolder -ChildPath 'package.nupkg'
    $null = New-Item -Path $PackageFolder -ItemType Directory -Force

    if (-not (Test-Path -LiteralPath $PackagePath -PathType Leaf)) {
        Invoke-WebRequest -Uri $Artifact.Url -OutFile $PackagePath -UseBasicParsing
    }

    $ActualHash = (Get-FileHash -LiteralPath $PackagePath -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($ActualHash -ne $Artifact.Sha256.ToLowerInvariant()) {
        Remove-Item -LiteralPath $PackagePath -Force
        throw ("'{0}' {1} hashes to {2}, but its lock pins {3}." -f $Artifact.Id, $Artifact.Version, $ActualHash, $Artifact.Sha256)
    }

    $TargetPath = Join-Path $PackageFolder -ChildPath $AssemblySource
    if (-not (Test-Path -LiteralPath $TargetPath -PathType Leaf)) {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $Archive = [System.IO.Compression.ZipFile]::OpenRead($PackagePath)
        try {
            $Entry = $Archive.GetEntry($AssemblySource)
            if ($null -eq $Entry) {
                throw ("'{0}' {1} has no '{2}'." -f $Artifact.Id, $Artifact.Version, $AssemblySource)
            }
            $null = New-Item -Path (Split-Path $TargetPath -Parent) -ItemType Directory -Force
            [System.IO.Compression.ZipFileExtensions]::ExtractToFile($Entry, $TargetPath, $true)
        }
        finally {
            $Archive.Dispose()
        }
    }

    return $TargetPath
}

function Invoke-SharedLoadScenario {
    <#
    .SYNOPSIS
        Stages the files for one scenario and replays it in a fresh pwsh process.

    .DESCRIPTION
        A fresh process per scenario, because an assembly cannot be unloaded from the default load
        context: replaying a second order in the same process would start from the first one's state.

    .PARAMETER Scenario
        One scenario from Get-SharedLoadScenario, its steps already carrying StagedFile.

    .OUTPUTS
        The harness result (Steps and Loaded), parsed from JSON.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory = $true)]
        [PSCustomObject]$Scenario,

        [Parameter(Mandatory = $true)]
        [hashtable]$RepositoryRoot,

        [Parameter(Mandatory = $true)]
        [string]$WorkingPath
    )

    $ScenarioFolder = Join-Path $WorkingPath -ChildPath ([guid]::NewGuid().ToString('N'))
    $null = New-Item -Path $ScenarioFolder -ItemType Directory -Force

    $StepIndex = 0
    $Steps = foreach ($Step in $Scenario.Steps) {
        $StepIndex++
        # Each step gets its own stage folder, as each module has its own install folder in reality:
        # two modules loading the "same" file from the same path would not be the situation under test.
        $StageRoot = Join-Path $ScenarioFolder -ChildPath ('{0}-{1}' -f $StepIndex, $Step.Repository)
        $AssemblyPath = Join-Path $StageRoot -ChildPath $Step.StagePath
        $null = New-Item -Path (Split-Path $AssemblyPath -Parent) -ItemType Directory -Force
        Copy-Item -LiteralPath $Step.StagedFile -Destination $AssemblyPath -Force

        [PSCustomObject]@{
            Repository   = $Step.Repository
            Loader       = $Step.Loader
            StageRoot    = $StageRoot
            AssemblyPath = $AssemblyPath
            AssemblyName = [System.IO.Path]::GetFileNameWithoutExtension($Step.StagePath)
            Files        = @($Step.Files | ForEach-Object { Join-Path $RepositoryRoot[$Step.Repository] -ChildPath $_ })
        }
    }

    $InputPath = Join-Path $ScenarioFolder -ChildPath 'scenario.json'
    $ResultPath = Join-Path $ScenarioFolder -ChildPath 'result.json'
    ConvertTo-Json -InputObject @{ Steps = @($Steps) } -Depth 5 | Set-Content -LiteralPath $InputPath -Encoding utf8

    $Harness = Join-Path $PSScriptRoot -ChildPath 'Invoke-SharedAssemblyLoadScenario.ps1'
    $PwshPath = (Get-Process -Id $PID).Path
    & $PwshPath -NoProfile -NonInteractive -File $Harness -ScenarioPath $InputPath -ResultPath $ResultPath
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $ResultPath -PathType Leaf)) {
        throw ("The load scenario '{0}' did not complete (exit code {1})." -f $Scenario.Name, $LASTEXITCODE)
    }

    return (Get-Content -LiteralPath $ResultPath -Raw | ConvertFrom-Json)
}

function Format-SharedDependencyReport {
    <#
    .SYNOPSIS
        The Markdown report for the job summary and the console. Pure.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$Pin,

        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$Scenario,

        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$Finding
    )

    $Lines = [System.Collections.Generic.List[string]]::new()
    $Lines.Add('## Shared dependency alignment')
    $Lines.Add('')
    $Lines.Add('| Package | Pins | Aligned |')
    $Lines.Add('|---|---|---|')
    foreach ($Item in $Pin) {
        $PinText = ($Item.Pins | ForEach-Object { '{0} {1}' -f $_.Repository, $_.Version }) -join '<br>'
        $Lines.Add(('| `{0}` | {1} | {2} |' -f $Item.PackageId, $PinText, $(if ($Item.Aligned) { 'yes' } else { '**no**' })))
    }
    $Lines.Add('')
    $Lines.Add('| Load order | Result |')
    $Lines.Add('|---|---|')
    foreach ($Item in $Scenario) {
        $Failed = @($Finding | Where-Object { $_.Scenario -eq $Item.Name })
        $Lines.Add(('| {0} | {1} |' -f $Item.Name, $(if ($Failed.Count -eq 0) { 'ok' } else { '**{0} finding(s)**' -f $Failed.Count })))
    }

    $Misaligned = @($Pin | Where-Object { -not $_.Aligned })
    if ($Misaligned.Count -gt 0 -or $Finding.Count -gt 0) {
        $Lines.Add('')
        $Lines.Add('### Findings')
        $Lines.Add('')
        foreach ($Item in $Misaligned) {
            $Lines.Add(('- `{0}` is pinned at different versions: {1}. Move every repository to the same version.' -f $Item.PackageId, (($Item.Pins | ForEach-Object { '{0} {1}' -f $_.Repository, $_.Version }) -join ', ')))
        }
        foreach ($Item in $Finding) {
            $Lines.Add(('- {0} ({1}): {2}' -f $Item.Scenario, $Item.Kind, $Item.Message))
        }
    }

    return ($Lines -join [Environment]::NewLine)
}
