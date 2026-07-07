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
    [string[]] $ExcludeExtension = @()
)

Set-StrictMode -Version Latest

$scriptRoot = $PSScriptRoot
$repoRoot = Split-Path -Parent $scriptRoot
$extensionsLibrary = Join-Path $scriptRoot 'lib\extensions.ps1'
$progressLibrary = Join-Path $scriptRoot 'lib\progress.ps1'

. $extensionsLibrary
. $progressLibrary

$catalog = Get-DotfilesExtensionCatalog -RepositoryRoot $repoRoot
$selection = Resolve-DotfilesExtensionSelection `
    -Catalog $catalog `
    -Profile $ExtensionProfile `
    -IncludeExtension $IncludeExtension `
    -ExcludeExtension $ExcludeExtension

$results = New-Object System.Collections.Generic.List[object]
$totalSteps = $selection.SelectedIds.Count + $selection.DisabledIds.Count
$progressState = New-DotfilesProgressState -Activity 'Bootstrap terminal extensions' -Total $totalSteps

Write-DotfilesProgressHeader `
    -Title "Bootstrap profile: $($selection.Profile)" `
    -Detail "Selected: $($selection.SelectedIds.Count); disabled: $($selection.DisabledIds.Count); WhatIf: $WhatIfPreference"

foreach ($id in $selection.SelectedIds) {
    $extension = Get-DotfilesExtensionById -Catalog $catalog -Id $id
    Write-DotfilesProgressStepStart -State $progressState -Id $extension.id -Name $extension.name -Action 'checking'
    $result = Install-DotfilesExtension -Catalog $catalog -Extension $extension -WhatIf:$WhatIfPreference
    $results.Add($result)
    Write-DotfilesProgressStepResult -State $progressState -Result $result
}

foreach ($id in $selection.DisabledIds) {
    $extension = Get-DotfilesExtensionById -Catalog $catalog -Id $id
    Write-DotfilesProgressStepStart -State $progressState -Id $extension.id -Name $extension.name -Action 'disabled by selection'
    $result = New-DotfilesExtensionResult -Extension $extension -Status 'disabled' -Detail 'Disabled by selection.'
    $results.Add($result)
    Write-DotfilesProgressStepResult -State $progressState -Result $result
}

Complete-DotfilesProgress -State $progressState
Write-DotfilesProgressSummary -Results @($results.ToArray()) -Title 'Bootstrap summary'

Write-Host ''
Write-Host "Bootstrap results ($($selection.Profile))"
$results | Format-Table -AutoSize Id, Name, Kind, Role, Status, Detail

$blocking = @($results | Where-Object { $_.Status -eq 'error' })

if ($blocking.Count -gt 0) {
    exit 1
}
