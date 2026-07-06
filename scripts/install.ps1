<#
.SYNOPSIS
Installs this repository as live terminal dotfiles.

.DESCRIPTION
Creates live links from the user's configuration locations to this repository
and adds a managed loader block to the current PowerShell profile.

The installer is conservative by default. Existing targets are not replaced
unless -Force is provided. All filesystem write operations support -WhatIf.

.PARAMETER Force
Backs up conflicting existing targets and replaces them with links to this
repository. Directory configuration targets are moved to timestamped backups.
The PowerShell profile is copied to a timestamped backup before a loader block
is appended.

.PARAMETER SkipPowerShellProfile
Skips creation or update of the PowerShell profile loader block.

.EXAMPLE
pwsh -NoLogo -NoProfile -File scripts\install.ps1 -WhatIf

Shows the planned installation without changing files.

.EXAMPLE
pwsh -NoLogo -NoProfile -File scripts\install.ps1 -Force

Installs the live links and updates the PowerShell profile loader, backing up
conflicting targets first.

.EXAMPLE
pwsh -NoLogo -NoProfile -File scripts\install.ps1 -Force -SkipPowerShellProfile

Installs linked terminal config directories without touching the PowerShell
profile.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter()]
    [switch] $Force,

    [Parameter()]
    [switch] $SkipPowerShellProfile
)

Set-StrictMode -Version Latest

$scriptRoot = $PSScriptRoot
$repoRoot = Split-Path -Parent $scriptRoot
$linksLibrary = Join-Path $scriptRoot 'lib\links.ps1'

. $linksLibrary

function New-InstallResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [string] $Status,

        [string] $Target,

        [string] $Detail
    )

    return [pscustomobject]@{
        Name   = $Name
        Status = $Status
        Target = $Target
        Detail = $Detail
    }
}

function Test-InstallCommand {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter()]
        [switch] $Required
    )

    $command = Get-Command $Name -ErrorAction SilentlyContinue
    $status = if ($command) { 'found' } elseif ($Required) { 'missing' } else { 'optional-missing' }
    $detail = if ($command) { $command.Source } elseif ($Required) { 'Required for the configured terminal setup.' } else { 'Optional convenience dependency.' }

    return New-InstallResult -Name $Name -Status $status -Target $null -Detail $detail
}

function Test-InstallModule {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter()]
        [switch] $Required
    )

    $module = Get-Module -ListAvailable -Name $Name | Select-Object -First 1
    $status = if ($module) { 'found' } elseif ($Required) { 'missing' } else { 'optional-missing' }
    $detail = if ($module) { $module.Path } elseif ($Required) { 'Required PowerShell module is missing.' } else { 'Optional PowerShell module is missing.' }

    return New-InstallResult -Name $Name -Status $status -Target $null -Detail $detail
}

function Escape-PowerShellSingleQuotedString {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Value
    )

    return $Value.Replace("'", "''")
}

function Set-PowerShellProfileLoader {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string] $SourceProfile,

        [Parameter(Mandatory = $true)]
        [string] $TargetProfile
    )

    $sourceFull = Resolve-DotfilesFullPath -Path $SourceProfile
    $targetFull = Resolve-DotfilesFullPath -Path $TargetProfile

    if (-not (Test-Path -LiteralPath $sourceFull)) {
        return New-InstallResult -Name 'PowerShell profile' -Status 'missing-source' -Target $targetFull -Detail 'Repository profile does not exist.'
    }

    if (Test-DotfilesSamePath -Left $sourceFull -Right $targetFull) {
        return New-InstallResult -Name 'PowerShell profile' -Status 'exists' -Target $targetFull -Detail 'Profile already points at the repository file.'
    }

    $beginMarker = '# >>> dotfiles managed profile loader >>>'
    $endMarker = '# <<< dotfiles managed profile loader <<<'
    $escapedSource = Escape-PowerShellSingleQuotedString -Value $sourceFull
    $lineEnding = [Environment]::NewLine
    $loaderBlock = @(
        $beginMarker
        '# This block is managed by dotfiles/scripts/install.ps1.'
        ". '$escapedSource'"
        $endMarker
    ) -join $lineEnding

    New-DotfilesParentDirectory -Path $targetFull -WhatIf:$WhatIfPreference

    if (-not (Test-Path -LiteralPath $targetFull)) {
        if ($PSCmdlet.ShouldProcess($targetFull, 'Create PowerShell profile loader')) {
            Set-Content -LiteralPath $targetFull -Value ($loaderBlock + $lineEnding) -Encoding utf8
        }

        return New-InstallResult -Name 'PowerShell profile' -Status 'created' -Target $targetFull -Detail 'Created loader profile.'
    }

    $targetItem = Get-Item -LiteralPath $targetFull -Force

    if ($targetItem.PSIsContainer) {
        return New-InstallResult -Name 'PowerShell profile' -Status 'conflict' -Target $targetFull -Detail 'Target profile path is a directory.'
    }

    $content = Get-Content -LiteralPath $targetFull -Raw
    $pattern = '(?s)' + [regex]::Escape($beginMarker) + '.*?' + [regex]::Escape($endMarker)

    if ($content -match $pattern) {
        $updated = [regex]::Replace($content, $pattern, [System.Text.RegularExpressions.MatchEvaluator] { param($match) $loaderBlock }, 1)

        if ($updated -eq $content) {
            return New-InstallResult -Name 'PowerShell profile' -Status 'exists' -Target $targetFull -Detail 'Loader block is already current.'
        }

        if ($PSCmdlet.ShouldProcess($targetFull, 'Update managed PowerShell profile loader block')) {
            Set-Content -LiteralPath $targetFull -Value $updated -NoNewline -Encoding utf8
        }

        return New-InstallResult -Name 'PowerShell profile' -Status 'updated' -Target $targetFull -Detail 'Updated managed loader block.'
    }

    $backupPath = Copy-DotfilesFileBackup -Path $targetFull -WhatIf:$WhatIfPreference
    $nextContent = $content.TrimEnd() + $lineEnding + $lineEnding + $loaderBlock + $lineEnding

    if ($PSCmdlet.ShouldProcess($targetFull, 'Append PowerShell profile loader')) {
        Set-Content -LiteralPath $targetFull -Value $nextContent -NoNewline -Encoding utf8
    }

    return New-InstallResult -Name 'PowerShell profile' -Status 'updated' -Target $targetFull -Detail "Copied existing profile to $backupPath and appended loader block."
}

$installResults = New-Object System.Collections.Generic.List[object]
$dependencyResults = New-Object System.Collections.Generic.List[object]

$dependencyResults.Add((Test-InstallCommand -Name 'pwsh' -Required))
$dependencyResults.Add((Test-InstallCommand -Name 'wezterm' -Required))
$dependencyResults.Add((Test-InstallCommand -Name 'oh-my-posh' -Required))
$dependencyResults.Add((Test-InstallCommand -Name 'rg'))
$dependencyResults.Add((Test-InstallCommand -Name 'eza'))
$dependencyResults.Add((Test-InstallModule -Name 'PSReadLine'))
$dependencyResults.Add((Test-InstallModule -Name 'Terminal-Icons'))

$configRoot = Join-Path $HOME '.config'
$weztermSource = Join-Path $repoRoot 'wezterm'
$weztermTarget = Join-Path $configRoot 'wezterm'
$ohMyPoshSource = Join-Path $repoRoot 'oh-my-posh'
$ohMyPoshTarget = Join-Path $configRoot 'oh-my-posh'
$profileSource = Join-Path $repoRoot 'powershell\Microsoft.PowerShell_profile.ps1'
$profileTarget = $PROFILE.CurrentUserCurrentHost

New-DotfilesDirectory -Path $configRoot -WhatIf:$WhatIfPreference

$installResults.Add((New-DotfilesLink -Name 'WezTerm config' -Source $weztermSource -Target $weztermTarget -Kind Directory -Force:$Force -WhatIf:$WhatIfPreference))
$installResults.Add((New-DotfilesLink -Name 'Oh My Posh config' -Source $ohMyPoshSource -Target $ohMyPoshTarget -Kind Directory -Force:$Force -WhatIf:$WhatIfPreference))

if ($SkipPowerShellProfile) {
    $installResults.Add((New-InstallResult -Name 'PowerShell profile' -Status 'skipped' -Target $profileTarget -Detail 'Skipped by -SkipPowerShellProfile.'))
}
else {
    $installResults.Add((Set-PowerShellProfileLoader -SourceProfile $profileSource -TargetProfile $profileTarget -WhatIf:$WhatIfPreference))
}

Write-Host ''
Write-Host 'Dependency check'
$dependencyResults | Format-Table -AutoSize Name, Status, Detail

Write-Host ''
Write-Host 'Install results'
$installResults | Format-Table -AutoSize Name, Status, Target, Detail

$missingRequired = @($dependencyResults | Where-Object { $_.Status -eq 'missing' })
$conflicts = @($installResults | Where-Object { $_.Status -eq 'conflict' })

if ($missingRequired.Count -gt 0 -or $conflicts.Count -gt 0) {
    exit 1
}
