<#
.SYNOPSIS
Installs selected terminal dependencies and extensions.

.DESCRIPTION
Reads dotfiles.extensions.json and installs the selected components through
their declared installers. This script is separate from install.ps1: bootstrap
installs external dependencies, install.ps1 links dotfiles and writes loaders.

All install operations support -WhatIf.

.PARAMETER Profile
Extension profile to install. Defaults to Default.

.PARAMETER IncludeExtension
Additional extension ids to install.

.PARAMETER ExcludeExtension
Extension ids to skip for this bootstrap run.

.PARAMETER OutputMode
Controls bootstrap progress output. Auto uses Tui in suitable interactive
terminals and falls back to Plain otherwise.

.EXAMPLE
pwsh -NoLogo -NoProfile -File scripts\bootstrap.ps1 -WhatIf

.EXAMPLE
pwsh -NoLogo -NoProfile -File scripts\bootstrap.ps1 -Profile Minimal

.EXAMPLE
pwsh -NoLogo -NoProfile -File scripts\bootstrap.ps1 -Profile Full -ExcludeExtension temperature-monitor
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
    [ValidateSet('Auto', 'Plain', 'Tui')]
    [string] $OutputMode = 'Auto'
)

Set-StrictMode -Version Latest

$scriptRoot = $PSScriptRoot
$repoRoot = Split-Path -Parent $scriptRoot
$extensionsLibrary = Join-Path $scriptRoot 'lib\extensions.ps1'
$progressLibrary = Join-Path $scriptRoot 'lib\progress.ps1'
$tuiLibrary = Join-Path $scriptRoot 'lib\tui.ps1'

. $extensionsLibrary
. $progressLibrary
. $tuiLibrary

$catalog = Get-DotfilesExtensionCatalog -RepositoryRoot $repoRoot
$selection = Resolve-DotfilesExtensionSelection `
    -Catalog $catalog `
    -Profile $ExtensionProfile `
    -IncludeExtension $IncludeExtension `
    -ExcludeExtension $ExcludeExtension

$results = New-Object System.Collections.Generic.List[object]
$totalSteps = $selection.SelectedIds.Count + $selection.DisabledIds.Count
$resolvedOutputMode = if ($OutputMode -eq 'Auto') {
    if (Test-DotfilesTuiSupported) {
        'Tui'
    }
    else {
        'Plain'
    }
}
else {
    $OutputMode
}

if ($resolvedOutputMode -eq 'Tui' -and -not (Test-DotfilesTuiSupported)) {
    Write-Warning 'TUI output is not available in this terminal. Falling back to Plain output.'
    $resolvedOutputMode = 'Plain'
}

$commandOutputMode = if ($resolvedOutputMode -eq 'Tui') { 'Capture' } else { 'Inherit' }

if ($resolvedOutputMode -eq 'Tui') {
    $frameAsset = Join-Path $repoRoot 'ascii-arts\Dread-Sigil-frames.txt'
    $frameSet = Read-DotfilesTuiFrameSet -Path $frameAsset
    $tuiState = New-DotfilesTuiState `
        -FrameSet $frameSet `
        -Title "Bootstrap profile: $($selection.Profile)" `
        -Total $totalSteps `
        -Theme (New-DotfilesTuiObsidianRitualTheme)
}
else {
    $progressState = New-DotfilesProgressState -Activity 'Bootstrap terminal extensions' -Total $totalSteps

    Write-DotfilesProgressHeader `
        -Title "Bootstrap profile: $($selection.Profile)" `
        -Detail "Selected: $($selection.SelectedIds.Count); disabled: $($selection.DisabledIds.Count); WhatIf: $WhatIfPreference"
}

function Resolve-DotfilesBootstrapTuiOperationResult {
    [CmdletBinding()]
    param(
        [Parameter()]
        [object[]] $Output = @(),

        [Parameter(Mandatory = $true)]
        [object] $Extension
    )

    $result = @(
        $Output |
            Where-Object {
                $null -ne $_.PSObject.Properties['Id'] -and
                $null -ne $_.PSObject.Properties['Status']
            } |
            Select-Object -Last 1
    )

    if ($result.Count -gt 0) {
        return $result[0]
    }

    $operationError = @(
        $Output |
            Where-Object { $null -ne $_.PSObject.Properties['DotfilesOperationError'] } |
            Select-Object -Last 1
    )
    $detail = if ($operationError.Count -gt 0) {
        [string] $operationError[0].Message
    }
    else {
        'TUI background operation did not return a bootstrap result.'
    }

    return New-DotfilesExtensionResult -Extension $Extension -Status 'error' -Detail $detail
}

$installOperation = {
    param(
        [string] $ExtensionsLibrary,
        [string] $RepositoryRoot,
        [string] $ExtensionId,
        [string] $CommandOutputMode,
        [bool] $WhatIfEnabled
    )

    try {
        Set-StrictMode -Version Latest
        . $ExtensionsLibrary

        $operationCatalog = Get-DotfilesExtensionCatalog -RepositoryRoot $RepositoryRoot
        $operationExtension = Get-DotfilesExtensionById -Catalog $operationCatalog -Id $ExtensionId

        Install-DotfilesExtension `
            -Catalog $operationCatalog `
            -Extension $operationExtension `
            -CommandOutputMode $CommandOutputMode `
            -WhatIf:$WhatIfEnabled
    }
    catch {
        [pscustomobject]@{
            DotfilesOperationError = $true
            Message                = $_.Exception.Message
        }
    }
}

if ($resolvedOutputMode -eq 'Tui') {
    Hide-DotfilesTuiCursor
}

try {
    foreach ($id in $selection.SelectedIds) {
        $extension = Get-DotfilesExtensionById -Catalog $catalog -Id $id

        try {
            if ($resolvedOutputMode -eq 'Tui') {
                $operationOutput = Invoke-DotfilesTuiStepOperation `
                    -State $tuiState `
                    -Extension $extension `
                    -Action 'checking' `
                    -Operation $installOperation `
                    -ArgumentList @($extensionsLibrary, $repoRoot, $extension.id, $commandOutputMode, [bool] $WhatIfPreference)

                $result = Resolve-DotfilesBootstrapTuiOperationResult -Output $operationOutput -Extension $extension
            }
            else {
                Write-DotfilesProgressStepStart -State $progressState -Id $extension.id -Name $extension.name -Action 'checking'

                $result = Install-DotfilesExtension `
                    -Catalog $catalog `
                    -Extension $extension `
                    -CommandOutputMode $commandOutputMode `
                    -WhatIf:$WhatIfPreference
            }
        }
        catch {
            $result = New-DotfilesExtensionResult -Extension $extension -Status 'error' -Detail $_.Exception.Message
        }

        $results.Add($result)

        if ($resolvedOutputMode -eq 'Tui') {
            Complete-DotfilesTuiStep -State $tuiState -Result $result
        }
        else {
            Write-DotfilesProgressStepResult -State $progressState -Result $result
        }
    }

    foreach ($id in $selection.DisabledIds) {
        $extension = Get-DotfilesExtensionById -Catalog $catalog -Id $id

        if ($resolvedOutputMode -eq 'Tui') {
            Start-DotfilesTuiStep -State $tuiState -Extension $extension -Action 'disabled by selection'
        }
        else {
            Write-DotfilesProgressStepStart -State $progressState -Id $extension.id -Name $extension.name -Action 'disabled by selection'
        }

        $result = New-DotfilesExtensionResult -Extension $extension -Status 'disabled' -Detail 'Disabled by selection.'
        $results.Add($result)

        if ($resolvedOutputMode -eq 'Tui') {
            Complete-DotfilesTuiStep -State $tuiState -Result $result
        }
        else {
            Write-DotfilesProgressStepResult -State $progressState -Result $result
        }
    }

    if ($resolvedOutputMode -eq 'Plain') {
        Complete-DotfilesProgress -State $progressState
        Write-DotfilesProgressSummary -Results @($results.ToArray()) -Title 'Bootstrap summary'
    }
    else {
        Complete-DotfilesTui -State $tuiState
    }
}
finally {
    if ($resolvedOutputMode -eq 'Tui') {
        Show-DotfilesTuiCursor
    }
}

Write-Host ''
Write-Host "Bootstrap results ($($selection.Profile))"
Write-DotfilesResultTable -Results @($results.ToArray()) -Columns Id, Name, Kind, Role, Status, Detail

$blocking = @($results | Where-Object { $_.Status -eq 'error' })

if ($blocking.Count -gt 0) {
    exit 1
}
