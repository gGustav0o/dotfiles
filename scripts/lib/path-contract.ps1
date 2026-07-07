Set-StrictMode -Version Latest

function Read-DotfilesPathContract {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    $fullPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)

    if (-not (Test-Path -LiteralPath $fullPath)) {
        throw "Dotfiles path contract is missing: $fullPath"
    }

    $contract = [ordered]@{}
    $section = $null
    $lineNumber = 0

    foreach ($line in Get-Content -LiteralPath $fullPath -ErrorAction Stop) {
        $lineNumber++
        $trimmed = $line.Trim()

        if ([string]::IsNullOrWhiteSpace($trimmed) -or $trimmed.StartsWith('#') -or $trimmed.StartsWith(';')) {
            continue
        }

        if ($trimmed -match '^\[(?<name>[A-Za-z][A-Za-z0-9_-]*)\]$') {
            $section = $Matches.name

            if (-not $contract.Contains($section)) {
                $contract[$section] = [ordered]@{}
            }

            continue
        }

        if ($null -eq $section) {
            throw "Invalid dotfiles path contract line ${lineNumber}: value appears before a section."
        }

        if ($trimmed -notmatch '^(?<key>[A-Za-z][A-Za-z0-9_]*)\s*=\s*(?<value>.+)$') {
            throw "Invalid dotfiles path contract line ${lineNumber}: $line"
        }

        $contract[$section][$Matches.key] = $Matches.value.Trim()
    }

    return $contract
}

function Join-DotfilesContractPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Root,

        [Parameter(Mandatory = $true)]
        [string] $RelativePath
    )

    if ([System.IO.Path]::IsPathRooted($RelativePath)) {
        throw "Dotfiles source path contract must use relative paths: $RelativePath"
    }

    return Join-Path $Root $RelativePath
}

function Get-DotfilesSourcePathsFromContract {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot,

        [Parameter()]
        [string] $ContractPath = (Join-Path $RepositoryRoot 'dotfiles.paths')
    )

    $root = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($RepositoryRoot)
    $contract = Read-DotfilesPathContract -Path $ContractPath

    if (-not $contract.Contains('source')) {
        throw "Dotfiles path contract does not contain a [source] section: $ContractPath"
    }

    $source = $contract['source']
    $requiredKeys = @(
        'PowerShell',
        'PowerShellProfile',
        'PowerShellModules',
        'Scripts',
        'WezTerm',
        'WezTermConfig',
        'OhMyPosh',
        'OhMyPoshConfig',
        'Media',
        'TerminalTheme',
        'CpuTemperatureProbe'
    )

    foreach ($key in $requiredKeys) {
        if (-not $source.Contains($key) -or [string]::IsNullOrWhiteSpace($source[$key])) {
            throw "Dotfiles path contract is missing source path '$key': $ContractPath"
        }
    }

    return [pscustomobject]@{
        Root                = $root
        PowerShell          = Join-DotfilesContractPath -Root $root -RelativePath $source['PowerShell']
        PowerShellProfile   = Join-DotfilesContractPath -Root $root -RelativePath $source['PowerShellProfile']
        PowerShellModules   = Join-DotfilesContractPath -Root $root -RelativePath $source['PowerShellModules']
        Scripts             = Join-DotfilesContractPath -Root $root -RelativePath $source['Scripts']
        WezTerm             = Join-DotfilesContractPath -Root $root -RelativePath $source['WezTerm']
        WezTermConfig       = Join-DotfilesContractPath -Root $root -RelativePath $source['WezTermConfig']
        OhMyPosh            = Join-DotfilesContractPath -Root $root -RelativePath $source['OhMyPosh']
        OhMyPoshConfig      = Join-DotfilesContractPath -Root $root -RelativePath $source['OhMyPoshConfig']
        Media               = Join-DotfilesContractPath -Root $root -RelativePath $source['Media']
        TerminalTheme       = Join-DotfilesContractPath -Root $root -RelativePath $source['TerminalTheme']
        CpuTemperatureProbe = Join-DotfilesContractPath -Root $root -RelativePath $source['CpuTemperatureProbe']
    }
}
