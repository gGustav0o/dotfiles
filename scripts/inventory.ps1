<#
.SYNOPSIS
Shows the selected terminal dependency and extension inventory.

.DESCRIPTION
Reads dotfiles.extensions.json, resolves the selected profile plus explicit
include/exclude overrides, and reports current detection state. This script is
read-only.

.PARAMETER Profile
Extension profile to inspect. Defaults to Default.

.PARAMETER IncludeExtension
Additional extension ids to include in the inventory.

.PARAMETER ExcludeExtension
Extension ids to disable for this inventory run.

.EXAMPLE
pwsh -NoLogo -NoProfile -File scripts\inventory.ps1

.EXAMPLE
pwsh -NoLogo -NoProfile -File scripts\inventory.ps1 -Profile Full -ExcludeExtension temperature-monitor
#>
[CmdletBinding()]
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

. $extensionsLibrary

$catalog = Get-DotfilesExtensionCatalog -RepositoryRoot $repoRoot
$selection = Resolve-DotfilesExtensionSelection `
    -Catalog $catalog `
    -Profile $ExtensionProfile `
    -IncludeExtension $IncludeExtension `
    -ExcludeExtension $ExcludeExtension

$inventory = @(Get-DotfilesExtensionInventory -Catalog $catalog -Selection $selection)

Write-Host ''
Write-Host "Extension inventory ($($selection.Profile))"
$inventory | Format-Table -AutoSize Id, Name, Kind, Role, Status, Source, Detail

$missingRequired = @($inventory | Where-Object { $_.Status -eq 'missing' })

if ($missingRequired.Count -gt 0) {
    exit 1
}
