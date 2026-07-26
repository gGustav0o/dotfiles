#requires -Version 7.0

[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter(Position = 0)]
    [ValidateSet('doctor', 'install-missing')]
    [string] $Command = 'doctor',

    [Parameter()]
    [switch] $Json,

    [Parameter()]
    [switch] $OfferInstall
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$agentsLibrary = Join-Path $PSScriptRoot 'lib\Agent.Tools.ps1'
$progressLibrary = Join-Path (Split-Path -Parent $PSScriptRoot) 'lib\progress.ps1'

. $agentsLibrary
. $progressLibrary

function Write-AgentInstallPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object[]] $Tool
    )

    if ($Tool.Count -eq 0) {
        Write-Host ''
        Write-Host 'Auto-install plan: none'
        return
    }

    $plan = @(
        foreach ($item in $Tool) {
            [pscustomobject]@{
                Id = $item.Id
                Status = $item.Status
                PackageManager = $item.PackageManager
                Command = Format-AgentCommandLine -Command $item.InstallCommand
            }
        }
    )

    Write-Host ''
    Write-Host 'Auto-install plan'
    Write-DotfilesResultTable `
        -Results $plan `
        -Columns Id, Status, PackageManager, Command
}

function Write-AgentManualActions {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object[]] $Tool
    )

    if ($Tool.Count -eq 0) {
        return
    }

    Write-Host ''
    Write-Host 'Manual actions'

    foreach ($item in $Tool) {
        Write-Host ''
        Write-Host "  $($item.Id): $($item.InstallHint)"

        if (-not [string]::IsNullOrWhiteSpace($item.ManualReason)) {
            Write-Host "    Reason: $($item.ManualReason)"
        }

        foreach ($commandLine in @($item.SuggestedCommands)) {
            if (-not [string]::IsNullOrWhiteSpace($commandLine)) {
                Write-Host "    Command: $commandLine"
            }
        }

        if (-not [string]::IsNullOrWhiteSpace($item.DocsUrl)) {
            Write-Host "    Docs: $($item.DocsUrl)"
        }

        if (-not [string]::IsNullOrWhiteSpace($item.DownloadUrl)) {
            Write-Host "    Download: $($item.DownloadUrl)"
        }
    }
}

switch ($Command) {
    'doctor' {
        $results = @(Get-AgentToolDoctorResult)

        if ($Json) {
            $results | ConvertTo-Json -Depth 5
        }
        else {
            Write-Host ''
            Write-Host 'Agent tool doctor'
            Write-DotfilesResultTable `
                -Results $results `
                -Columns Id, Status, Version, Detail, RemediationCommand `
                -StatusForegroundColors @{
                    missing = [System.ConsoleColor]::Red
                    partial = [System.ConsoleColor]::DarkYellow
                    'available-not-active' = [System.ConsoleColor]::DarkYellow
                    'missing-workload' = [System.ConsoleColor]::Red
                    blocked = [System.ConsoleColor]::DarkYellow
                    manual = [System.ConsoleColor]::DarkYellow
                } `
                -ErrorStatuses @('error')

            if ($OfferInstall) {
                Write-AgentInstallPlan -Tool @(Get-AgentAutoInstallCandidate -Result $results)
                Write-AgentManualActions -Tool @(Get-AgentManualActionCandidate -Result $results)
            }
        }

        if (Test-AgentToolDoctorPassed -Result $results) {
            exit 0
        }

        exit 1
    }

    'install-missing' {
        $before = @(Get-AgentToolDoctorResult)
        $autoInstall = @(Get-AgentAutoInstallCandidate -Result $before)
        $manual = @(Get-AgentManualActionCandidate -Result $before)

        Write-AgentInstallPlan -Tool $autoInstall
        Write-AgentManualActions -Tool $manual

        if ($autoInstall.Count -eq 0) {
            if ($manual.Count -gt 0) {
                Write-Host ''
                Write-Host 'No auto-installable missing tools were found. Complete the manual actions above.'
                exit 1
            }

            Write-Host ''
            Write-Host 'No missing auto-installable tools were found.'
            exit 0
        }

        $installResults = @(Install-AgentAutoInstallableTools -Tool $autoInstall -WhatIf:$WhatIfPreference)

        Write-Host ''
        Write-Host 'Install results'
        Write-DotfilesResultTable `
            -Results $installResults `
            -Columns Id, Status, Detail `
            -StatusForegroundColors @{
                'would-install' = [System.ConsoleColor]::DarkYellow
                installed = [System.ConsoleColor]::Green
                manual = [System.ConsoleColor]::DarkYellow
            }

        if ($WhatIfPreference) {
            exit 0
        }

        $failed = @($installResults | Where-Object { $_.Status -eq 'error' })

        if ($failed.Count -gt 0) {
            exit 1
        }

        Write-Host ''
        Write-Host 'Re-running agent tool doctor'

        $after = @(Get-AgentToolDoctorResult)
        Write-DotfilesResultTable `
            -Results $after `
            -Columns Id, Status, Version, Detail, RemediationCommand `
            -StatusForegroundColors @{
                missing = [System.ConsoleColor]::Red
                partial = [System.ConsoleColor]::DarkYellow
                'available-not-active' = [System.ConsoleColor]::DarkYellow
                'missing-workload' = [System.ConsoleColor]::Red
                blocked = [System.ConsoleColor]::DarkYellow
                manual = [System.ConsoleColor]::DarkYellow
            } `
            -ErrorStatuses @('error')

        if (Test-AgentToolDoctorPassed -Result $after) {
            exit 0
        }

        exit 1
    }
}
