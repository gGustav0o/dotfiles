<#
.SYNOPSIS
Removes managed dotfiles install artifacts.

.DESCRIPTION
Removes only artifacts that can be proven to be owned by this repository:
managed config links and managed loader blocks/files. It does not uninstall
external programs, PowerShell modules, backups, or generated repository files.

All filesystem write operations support -WhatIf.

.PARAMETER Component
Managed component(s) to remove. `WezTerm` is a group that includes
`WezTermEntrypoint` and `WezTermConfig`. Defaults to All.

.EXAMPLE
pwsh -NoLogo -NoProfile -File scripts\uninstall.ps1 -WhatIf

Shows the planned uninstall without changing files.

.EXAMPLE
pwsh -NoLogo -NoProfile -File scripts\uninstall.ps1 -Component WezTerm,PowerShellProfile

Removes only managed WezTerm artifacts and the PowerShell profile loader.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter()]
    [string[]] $Component = @('All')
)

Set-StrictMode -Version Latest

$scriptRoot = $PSScriptRoot
$repoRoot = Split-Path -Parent $scriptRoot
$linksLibrary = Join-Path $scriptRoot 'lib\links.ps1'
$pathsLibrary = Join-Path $scriptRoot 'lib\paths.ps1'
$progressLibrary = Join-Path $scriptRoot 'lib\progress.ps1'

. $linksLibrary
. $pathsLibrary
. $progressLibrary

function Resolve-DotfilesUninstallComponentSelection {
    [CmdletBinding()]
    param(
        [Parameter()]
        [string[]] $Component = @('All')
    )

    $ordered = @(
        'WezTermEntrypoint',
        'WezTermConfig',
        'OhMyPosh',
        'PowerShellProfile'
    )
    $allowed = @('All', 'WezTerm') + $ordered
    $requested = @(
        foreach ($item in @($Component)) {
            foreach ($part in ([string] $item) -split ',') {
                $trimmed = $part.Trim()

                if (-not [string]::IsNullOrWhiteSpace($trimmed)) {
                    $trimmed
                }
            }
        }
    )

    foreach ($item in $requested) {
        if ($allowed -notcontains $item) {
            throw "Unknown uninstall component '$item'. Allowed values: $($allowed -join ', ')"
        }
    }

    if ($requested -contains 'All') {
        return $ordered
    }

    $selected = New-Object System.Collections.Generic.List[string]

    if ($requested -contains 'WezTerm') {
        $selected.Add('WezTermEntrypoint')
        $selected.Add('WezTermConfig')
    }

    foreach ($candidate in $ordered) {
        if ($requested -contains $candidate -and -not $selected.Contains($candidate)) {
            $selected.Add($candidate)
        }
    }

    return @($selected.ToArray())
}

function ConvertTo-DotfilesPowerShellSingleQuotedString {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Value
    )

    return $Value.Replace("'", "''")
}

function Remove-DotfilesWezTermEntrypoint {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Paths
    )

    $sourceConfig = Resolve-DotfilesFullPath -Path $Paths.Source.WezTermConfig
    $expectedNeedle = ConvertTo-DotfilesLuaSingleQuotedString -Value $sourceConfig

    return Remove-DotfilesManagedBlock `
        -Name 'WezTerm entrypoint' `
        -Path $Paths.Install.WezTermEntrypoint `
        -BeginMarker '-- >>> dotfiles managed wezterm loader >>>' `
        -EndMarker '-- <<< dotfiles managed wezterm loader <<<' `
        -ExpectedNeedle $expectedNeedle `
        -WhatIf:$WhatIfPreference
}

function Remove-DotfilesPowerShellProfileLoader {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Paths
    )

    $sourceProfile = Resolve-DotfilesFullPath -Path $Paths.Source.PowerShellProfile
    $expectedNeedle = ConvertTo-DotfilesPowerShellSingleQuotedString -Value $sourceProfile

    return Remove-DotfilesManagedBlock `
        -Name 'PowerShell profile' `
        -Path $Paths.Install.PowerShellProfile `
        -BeginMarker '# >>> dotfiles managed profile loader >>>' `
        -EndMarker '# <<< dotfiles managed profile loader <<<' `
        -ExpectedNeedle $expectedNeedle `
        -WhatIf:$WhatIfPreference
}

$paths = Get-DotfilesPathSet -RepositoryRoot $repoRoot
$selectedComponents = Resolve-DotfilesUninstallComponentSelection -Component $Component
$results = New-Object System.Collections.Generic.List[object]

foreach ($selectedComponent in $selectedComponents) {
    switch ($selectedComponent) {
        'WezTermEntrypoint' {
            $results.Add((Remove-DotfilesWezTermEntrypoint -Paths $paths -WhatIf:$WhatIfPreference))
        }

        'WezTermConfig' {
            $results.Add((
                    Remove-DotfilesManagedLink `
                        -Name 'WezTerm config' `
                        -Target $paths.Install.WezTerm `
                        -ExpectedTarget $paths.Source.WezTerm `
                        -WhatIf:$WhatIfPreference
                ))
        }

        'OhMyPosh' {
            $results.Add((
                    Remove-DotfilesManagedLink `
                        -Name 'Oh My Posh config' `
                        -Target $paths.Install.OhMyPosh `
                        -ExpectedTarget $paths.Source.OhMyPosh `
                        -WhatIf:$WhatIfPreference
                ))
        }

        'PowerShellProfile' {
            $results.Add((Remove-DotfilesPowerShellProfileLoader -Paths $paths -WhatIf:$WhatIfPreference))
        }
    }
}

Write-Host ''
Write-Host 'Uninstall results'
Write-DotfilesResultTable `
    -Results @($results.ToArray()) `
    -Columns Name, Status, Target, Detail `
    -StatusForegroundColors @{
        foreign = [System.ConsoleColor]::DarkYellow
        error   = [System.ConsoleColor]::Red
    }

$blockingResults = @($results | Where-Object { $_.Status -eq 'error' })

if ($blockingResults.Count -gt 0) {
    exit 1
}
