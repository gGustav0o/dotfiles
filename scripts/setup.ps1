<#
.SYNOPSIS
Bootstraps dependencies, installs dotfiles, and runs validation.

.DESCRIPTION
This is the high-level entrypoint for a clean machine. It expects git and
winget to already be available. If PowerShell 7 is missing and the script is
started from Windows PowerShell, it installs PowerShell 7 through winget and
then tries to re-run itself with pwsh.

.PARAMETER Profile
Extension profile to bootstrap and validate. Defaults to Default.

.PARAMETER IncludeExtension
Additional extension ids to include.

.PARAMETER ExcludeExtension
Extension ids to skip.

.PARAMETER Force
Passed through to install.ps1 for managed link conflicts.

.PARAMETER SkipPowerShellProfile
Passed through to install.ps1.

.PARAMETER ReplacePowerShellProfile
Passed through to install.ps1.

.PARAMETER OutputMode
Passed through to bootstrap.ps1.

.EXAMPLE
powershell -ExecutionPolicy Bypass -File scripts\setup.ps1 -WhatIf

.EXAMPLE
pwsh -NoLogo -NoProfile -File scripts\setup.ps1 -Profile Full -ExcludeExtension temperature-monitor
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter()]
    [Alias('Profile')]
    [string] $ExtensionProfile = 'Default',

    [Parameter()]
    [string[]] $IncludeExtension = @(),

    [Parameter()]
    [string[]] $ExcludeExtension = @(),

    [Parameter()]
    [switch] $Force,

    [Parameter()]
    [switch] $SkipPowerShellProfile,

    [Parameter()]
    [switch] $ReplacePowerShellProfile,

    [Parameter()]
    [ValidateSet('Auto', 'Plain', 'Tui')]
    [string] $OutputMode = 'Auto'
)

Set-StrictMode -Version Latest

$scriptRoot = $PSScriptRoot
$repoRoot = Split-Path -Parent $scriptRoot
$bootstrapScript = Join-Path $scriptRoot 'bootstrap.ps1'
$installScript = Join-Path $scriptRoot 'install.ps1'
$checkScript = Join-Path $scriptRoot 'check.ps1'
$extensionsLibrary = Join-Path $scriptRoot 'lib\extensions.ps1'

. $extensionsLibrary

function New-DotfilesSetupForwardedArgs {
    $argsList = @('-NoLogo', '-NoProfile', '-File', $PSCommandPath, '-Profile', $ExtensionProfile)

    if ($IncludeExtension.Count -gt 0) {
        $argsList += '-IncludeExtension'
        $argsList += $IncludeExtension
    }

    if ($ExcludeExtension.Count -gt 0) {
        $argsList += '-ExcludeExtension'
        $argsList += $ExcludeExtension
    }

    if ($Force) {
        $argsList += '-Force'
    }

    if ($SkipPowerShellProfile) {
        $argsList += '-SkipPowerShellProfile'
    }

    if ($ReplacePowerShellProfile) {
        $argsList += '-ReplacePowerShellProfile'
    }

    if ($WhatIfPreference) {
        $argsList += '-WhatIf'
    }

    $argsList += '-OutputMode'
    $argsList += $OutputMode

    return $argsList
}

function Assert-DotfilesSetupPrerequisiteCommand {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name
    )

    if ($null -eq (Get-Command $Name -ErrorAction SilentlyContinue)) {
        throw "Required setup prerequisite '$Name' is not available on PATH."
    }
}

Assert-DotfilesSetupPrerequisiteCommand -Name 'git'
Assert-DotfilesSetupPrerequisiteCommand -Name 'winget'

$pwshCommand = Get-Command pwsh -ErrorAction SilentlyContinue
$isPowerShellCore = $PSVersionTable.PSEdition -eq 'Core'

if ($null -eq $pwshCommand) {
    if ($PSCmdlet.ShouldProcess('Microsoft.PowerShell', 'Install PowerShell 7 through winget')) {
        $powerShellInstallTimeoutSeconds = 900
        $wingetCommand = Get-Command winget -ErrorAction Stop
        $installResult = Invoke-DotfilesExternalCommand `
            -FilePath $wingetCommand.Source `
            -ArgumentList @(
                'install',
                '--id', 'Microsoft.PowerShell',
                '--exact',
                '--accept-package-agreements',
                '--accept-source-agreements'
            ) `
            -OutputMode Inherit `
            -TimeoutSeconds $powerShellInstallTimeoutSeconds

        if ($installResult.TimedOut -or $installResult.ExitCode -ne 0) {
            $detail = Format-DotfilesExternalCommandFailureDetail `
                -CommandName 'winget' `
                -ExitCode $installResult.ExitCode `
                -TimedOut $installResult.TimedOut `
                -StartFailed $installResult.StartFailed `
                -StartError $installResult.StartError `
                -TimeoutSeconds $powerShellInstallTimeoutSeconds
            throw "winget failed to install PowerShell 7. $detail"
        }
    }

    $pwshCommand = Get-Command pwsh -ErrorAction SilentlyContinue

    if ($null -eq $pwshCommand) {
        Write-Warning 'PowerShell 7 was installed or scheduled for installation, but pwsh is not available in the current PATH. Open a new terminal and rerun scripts\setup.ps1.'
        exit 1
    }
}

if (-not $isPowerShellCore) {
    $forwardedArgs = New-DotfilesSetupForwardedArgs
    $setupRerunTimeoutSeconds = 3600
    $setupResult = Invoke-DotfilesExternalCommand `
        -FilePath $pwshCommand.Source `
        -ArgumentList $forwardedArgs `
        -OutputMode Inherit `
        -TimeoutSeconds $setupRerunTimeoutSeconds

    if ($setupResult.TimedOut -or $setupResult.ExitCode -ne 0) {
        $detail = Format-DotfilesExternalCommandFailureDetail `
            -CommandName 'pwsh' `
            -ExitCode $setupResult.ExitCode `
            -TimedOut $setupResult.TimedOut `
            -StartFailed $setupResult.StartFailed `
            -StartError $setupResult.StartError `
            -TimeoutSeconds $setupRerunTimeoutSeconds
        throw "PowerShell 7 setup rerun failed. $detail"
    }

    exit 0
}

& $bootstrapScript `
    -Profile $ExtensionProfile `
    -IncludeExtension $IncludeExtension `
    -ExcludeExtension $ExcludeExtension `
    -OutputMode $OutputMode `
    -WhatIf:$WhatIfPreference

if (-not $?) {
    exit 1
}

    & $installScript `
    -Profile $ExtensionProfile `
    -IncludeExtension $IncludeExtension `
    -ExcludeExtension $ExcludeExtension `
    -Force:$Force `
    -SkipPowerShellProfile:$SkipPowerShellProfile `
    -ReplacePowerShellProfile:$ReplacePowerShellProfile `
    -WhatIf:$WhatIfPreference

if (-not $?) {
    exit 1
}

if (-not $WhatIfPreference) {
    & $checkScript

    if (-not $?) {
        exit 1
    }

    exit 0
}

Write-Host ''
Write-Host 'WhatIf setup completed. Validation was skipped because install changes were not applied.'
