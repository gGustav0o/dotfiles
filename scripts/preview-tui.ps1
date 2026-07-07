<#
.SYNOPSIS
Previews the bootstrap TUI renderer with fake extension events.

.DESCRIPTION
Runs a deterministic fake bootstrap sequence through the same TUI renderer used
by bootstrap.ps1. It does not read the extension manifest, does not run winget,
and does not install anything.

If the current terminal is not suitable for TUI rendering, the script prints the
same fake sequence as plain text so the event flow remains inspectable.

.PARAMETER DelayMs
Delay between fake events in milliseconds. Defaults to 220.

.PARAMETER ForceTui
Attempt TUI rendering even when the terminal capability check fails. This is
intended only for manual visual checks.

.EXAMPLE
pwsh -NoLogo -NoProfile -File scripts\preview-tui.ps1

.EXAMPLE
pwsh -NoLogo -NoProfile -File scripts\preview-tui.ps1 -DelayMs 120
#>
[CmdletBinding()]
param(
    [Parameter()]
    [ValidateRange(0, 5000)]
    [int] $DelayMs = 220,

    [Parameter()]
    [switch] $ForceTui
)

Set-StrictMode -Version Latest

$scriptRoot = $PSScriptRoot
$repoRoot = Split-Path -Parent $scriptRoot
$tuiLibrary = Join-Path $scriptRoot 'lib\tui.ps1'
$frameAsset = Join-Path $repoRoot 'ascii-arts\Dread-Sigil-frames.txt'

. $tuiLibrary

function New-DotfilesPreviewExtension {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Id,

        [Parameter(Mandatory = $true)]
        [string] $Name
    )

    return [pscustomobject]@{
        id   = $Id
        name = $Name
    }
}

function New-DotfilesPreviewResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Extension,

        [Parameter(Mandatory = $true)]
        [string] $Status,

        [Parameter()]
        [string] $Detail
    )

    return [pscustomobject]@{
        Id     = $Extension.id
        Name   = $Extension.name
        Kind   = 'preview'
        Role   = 'optional'
        Status = $Status
        Source = $null
        Detail = $Detail
    }
}

$events = @(
    [pscustomobject]@{
        Extension = New-DotfilesPreviewExtension -Id 'pwsh' -Name 'PowerShell 7'
        Status    = 'exists'
        Detail    = 'Already available on PATH.'
    }
    [pscustomobject]@{
        Extension = New-DotfilesPreviewExtension -Id 'bat' -Name 'bat'
        Status    = 'would-install'
        Detail    = 'Would install winget package sharkdp.bat.'
    }
    [pscustomobject]@{
        Extension = New-DotfilesPreviewExtension -Id 'fd' -Name 'fd'
        Status    = 'installed'
        Detail    = 'Installed winget package sharkdp.fd.'
    }
    [pscustomobject]@{
        Extension = New-DotfilesPreviewExtension -Id 'temperature-monitor' -Name 'CPU temperature provider'
        Status    = 'disabled'
        Detail    = 'Disabled by selection.'
    }
    [pscustomobject]@{
        Extension = New-DotfilesPreviewExtension -Id 'lazygit' -Name 'lazygit'
        Status    = 'error'
        Detail    = 'Preview failure frame.'
    }
)

$useTui = $ForceTui -or (Test-DotfilesTuiSupported)

if (-not $useTui) {
    Write-Host ''
    Write-Host 'TUI preview fallback'
    Write-Host 'The current terminal is not suitable for TUI rendering. Run this script in an interactive terminal with at least 100x28 cells to see the split-screen preview.'
    Write-Host ''

    $index = 0

    foreach ($event in $events) {
        $index++
        $result = New-DotfilesPreviewResult -Extension $event.Extension -Status $event.Status -Detail $event.Detail
        Write-Host ('[{0}/{1}] {2} - checking ({3})' -f $index, $events.Count, $event.Extension.id, $event.Extension.name)
        Write-Host ('[{0}/{1}] {2} - {3} - {4}' -f $index, $events.Count, $result.Id, $result.Status, $result.Detail)
    }

    exit 0
}

$frameSet = Read-DotfilesTuiFrameSet -Path $frameAsset
$state = New-DotfilesTuiState -FrameSet $frameSet -Title 'Bootstrap TUI preview' -Total $events.Count
$previewOperation = {
    param(
        [object] $Event,
        [int] $DelayMs
    )

    if ($DelayMs -gt 0) {
        Start-Sleep -Milliseconds $DelayMs
    }

    [pscustomobject]@{
        Id     = $Event.Extension.id
        Name   = $Event.Extension.name
        Kind   = 'preview'
        Role   = 'optional'
        Status = $Event.Status
        Source = $null
        Detail = $Event.Detail
    }
}

Hide-DotfilesTuiCursor

try {
    foreach ($event in $events) {
        $operationOutput = Invoke-DotfilesTuiStepOperation `
            -State $state `
            -Extension $event.Extension `
            -Action 'checking' `
            -Operation $previewOperation `
            -ArgumentList @($event, $DelayMs)

        $result = @(
            $operationOutput |
                Where-Object {
                    $null -ne $_.PSObject.Properties['Id'] -and
                    $null -ne $_.PSObject.Properties['Status']
                } |
                Select-Object -Last 1
        )[0]

        Complete-DotfilesTuiStep -State $state -Result $result

        if ($DelayMs -gt 0) {
            Start-Sleep -Milliseconds $DelayMs
        }
    }
}
finally {
    Show-DotfilesTuiCursor
    Write-Host ''
}
