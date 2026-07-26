#requires -Version 7.0

Set-StrictMode -Version Latest

$script:AgentRepositoryRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$script:AgentRepositoryExtensionsLibrary = Join-Path $script:AgentRepositoryRoot 'scripts\lib\extensions.ps1'

if (-not (Test-Path -LiteralPath $script:AgentRepositoryExtensionsLibrary)) {
    throw "Dotfiles extension library is missing: $script:AgentRepositoryExtensionsLibrary"
}

. $script:AgentRepositoryExtensionsLibrary

function New-AgentRepositoryDoctorResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Id,

        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [ValidateSet('pass', 'found', 'missing', 'partial', 'warn', 'fail', 'not-applicable')]
        [string] $Status,

        [Parameter()]
        [AllowEmptyString()]
        [string] $Detail = '',

        [Parameter()]
        [AllowEmptyString()]
        [string] $Path = '',

        [Parameter()]
        [AllowEmptyString()]
        [string] $Recommendation = ''
    )

    return [pscustomobject]@{
        Id = $Id
        Name = $Name
        Status = $Status
        Detail = $Detail
        Path = $Path
        Recommendation = $Recommendation
    }
}

function Resolve-AgentRepositoryInputPath {
    [CmdletBinding()]
    param(
        [Parameter()]
        [string] $Path = '.'
    )

    $resolved = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)

    if (-not (Test-Path -LiteralPath $resolved)) {
        throw "Path does not exist: $resolved"
    }

    $item = Get-Item -LiteralPath $resolved

    if (-not $item.PSIsContainer) {
        throw "Path is not a directory: $resolved"
    }

    return [System.IO.Path]::GetFullPath($resolved)
}

function Get-AgentGitRepositoryState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    $git = Get-Command git -ErrorAction SilentlyContinue

    if ($null -eq $git) {
        return [pscustomobject]@{
            IsGitRepository = $false
            GitAvailable = $false
            Root = $Path
            StatusLines = @()
            Detail = 'git is not available on PATH.'
        }
    }

    $rootResult = Invoke-DotfilesExternalCommand `
        -FilePath $git.Source `
        -ArgumentList @('-C', $Path, 'rev-parse', '--show-toplevel') `
        -OutputMode Capture `
        -TimeoutSeconds 15 `
        -TailLineLimit 20

    if ($rootResult.TimedOut -or $rootResult.ExitCode -ne 0) {
        return [pscustomobject]@{
            IsGitRepository = $false
            GitAvailable = $true
            Root = $Path
            StatusLines = @()
            Detail = 'Not a git repository.'
        }
    }

    $root = [string](@($rootResult.StdOutTail) | Select-Object -First 1)

    if ([string]::IsNullOrWhiteSpace($root)) {
        $root = $Path
    }

    $statusResult = Invoke-DotfilesExternalCommand `
        -FilePath $git.Source `
        -ArgumentList @('-C', $root, 'status', '--short') `
        -OutputMode Capture `
        -TimeoutSeconds 30 `
        -TailLineLimit 200

    $statusLines = @(
        @($statusResult.StdOutTail + $statusResult.StdErrTail) |
            Where-Object { -not [string]::IsNullOrWhiteSpace([string] $_) }
    )

    return [pscustomobject]@{
        IsGitRepository = $true
        GitAvailable = $true
        Root = [System.IO.Path]::GetFullPath($root.Trim())
        StatusLines = $statusLines
        Detail = if ($statusLines.Count -eq 0) { 'Working tree is clean.' } else { "Working tree has $($statusLines.Count) changed/untracked entries." }
    }
}

function Get-AgentRepositoryFileList {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot,

        [Parameter(Mandatory = $true)]
        [object] $GitState
    )

    if ($GitState.IsGitRepository -and $GitState.GitAvailable) {
        $git = Get-Command git -ErrorAction SilentlyContinue

        if ($null -ne $git) {
            $output = @(& $git.Source -C $RepositoryRoot ls-files --cached --others --exclude-standard 2>$null)

            if ($LASTEXITCODE -eq 0) {
                return @(
                    $output |
                        Where-Object { -not [string]::IsNullOrWhiteSpace([string] $_) } |
                        ForEach-Object { ([string] $_).Trim() }
                )
            }
        }
    }

    return @(
        Get-ChildItem -LiteralPath $RepositoryRoot -Recurse -File -ErrorAction SilentlyContinue |
            Where-Object {
                $_.FullName -notmatch '\\\.git\\' -and
                $_.FullName -notmatch '\\build\\' -and
                $_.FullName -notmatch '\\vcpkg_installed\\'
            } |
            Select-Object -First 200 |
            ForEach-Object {
                [System.IO.Path]::GetRelativePath($RepositoryRoot, $_.FullName)
            }
    )
}

function Get-AgentRepositoryShape {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot,

        [Parameter(Mandatory = $true)]
        [object] $GitState
    )

    $files = @(Get-AgentRepositoryFileList -RepositoryRoot $RepositoryRoot -GitState $GitState)
    $cppExtensions = @('.cpp', '.cc', '.cxx', '.c', '.h', '.hh', '.hpp', '.hxx')
    $cppFiles = @(
        $files |
            Where-Object {
                [System.IO.Path]::GetExtension([string] $_).ToLowerInvariant() -in $cppExtensions
            }
    )

    return [pscustomobject]@{
        Files = $files
        CppFileCount = $cppFiles.Count
        HasCMakeLists = Test-Path -LiteralPath (Join-Path $RepositoryRoot 'CMakeLists.txt')
        HasCMakePresets = Test-Path -LiteralPath (Join-Path $RepositoryRoot 'CMakePresets.json')
        HasCMakeUserPresets = Test-Path -LiteralPath (Join-Path $RepositoryRoot 'CMakeUserPresets.json')
        HasVcpkgManifest = Test-Path -LiteralPath (Join-Path $RepositoryRoot 'vcpkg.json')
        HasSrcDirectory = Test-Path -LiteralPath (Join-Path $RepositoryRoot 'src')
        HasIncludeDirectory = Test-Path -LiteralPath (Join-Path $RepositoryRoot 'include')
        HasTestsDirectory = Test-Path -LiteralPath (Join-Path $RepositoryRoot 'tests')
    }
}

function Get-AgentRepositoryDoctorResult {
    [CmdletBinding()]
    param(
        [Parameter()]
        [string] $Path = '.'
    )

    $targetPath = Resolve-AgentRepositoryInputPath -Path $Path
    $gitState = Get-AgentGitRepositoryState -Path $targetPath
    $repositoryRoot = if ($gitState.IsGitRepository) { $gitState.Root } else { $targetPath }
    $shape = Get-AgentRepositoryShape -RepositoryRoot $repositoryRoot -GitState $gitState

    $results = New-Object System.Collections.Generic.List[object]

    $results.Add((New-AgentRepositoryDoctorResult `
        -Id 'repo-root' `
        -Name 'Repository root' `
        -Status 'pass' `
        -Detail $(if ($gitState.IsGitRepository) { 'Resolved through git.' } else { 'Using the provided directory; git repository not detected.' }) `
        -Path $repositoryRoot))

    $results.Add((New-AgentRepositoryDoctorResult `
        -Id 'git-state' `
        -Name 'Git state' `
        -Status $(if (-not $gitState.GitAvailable) { 'warn' } elseif (-not $gitState.IsGitRepository) { 'not-applicable' } elseif ($gitState.StatusLines.Count -eq 0) { 'pass' } else { 'warn' }) `
        -Detail $gitState.Detail `
        -Path $repositoryRoot `
        -Recommendation $(if ($gitState.StatusLines.Count -gt 0) { 'Review git status before onboarding changes.' } else { '' })))

    $results.Add((New-AgentRepositoryDoctorResult `
        -Id 'project-shape' `
        -Name 'Project shape' `
        -Status $(if ($shape.HasCMakeLists -and $shape.CppFileCount -gt 0) { 'pass' } elseif ($shape.HasCMakeLists) { 'partial' } else { 'not-applicable' }) `
        -Detail "CMakeLists=$($shape.HasCMakeLists); C++ files=$($shape.CppFileCount); src=$($shape.HasSrcDirectory); include=$($shape.HasIncludeDirectory); tests=$($shape.HasTestsDirectory)" `
        -Path $repositoryRoot `
        -Recommendation $(if (-not $shape.HasCMakeLists) { 'C++/CMake init is not applicable until a CMakeLists.txt exists.' } else { '' })))

    $results.Add((New-AgentRepositoryDoctorResult `
        -Id 'cmake-presets' `
        -Name 'CMake presets' `
        -Status $(if ($shape.HasCMakePresets) { 'found' } else { 'missing' }) `
        -Detail "CMakePresets.json=$($shape.HasCMakePresets); CMakeUserPresets.json=$($shape.HasCMakeUserPresets)" `
        -Path $(Join-Path $repositoryRoot 'CMakePresets.json') `
        -Recommendation $(if (-not $shape.HasCMakePresets -and $shape.HasCMakeLists) { 'agent-repo init-cpp can add or merge a code-intel preset later.' } else { '' })))

    $results.Add((New-AgentRepositoryDoctorResult `
        -Id 'vcpkg-manifest' `
        -Name 'vcpkg manifest' `
        -Status $(if ($shape.HasVcpkgManifest) { 'found' } else { 'not-applicable' }) `
        -Detail $(if ($shape.HasVcpkgManifest) { 'vcpkg.json found.' } else { 'No vcpkg.json at repository root.' }) `
        -Path $(Join-Path $repositoryRoot 'vcpkg.json')))

    return [pscustomobject]@{
        TargetPath = $targetPath
        RepositoryRoot = $repositoryRoot
        GitState = $gitState
        Shape = $shape
        Results = @($results.ToArray())
    }
}
