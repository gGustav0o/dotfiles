Set-StrictMode -Version Latest

function New-DotfilesProgressState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Activity,

        [Parameter(Mandatory = $true)]
        [int] $Total
    )

    return [pscustomobject]@{
        Activity = $Activity
        Total    = $Total
        Index    = 0
    }
}

function Test-DotfilesProgressInteractive {
    try {
        return [Environment]::UserInteractive -and
            -not [Console]::IsOutputRedirected -and
            $env:CI -ne 'true' -and
            $env:GITHUB_ACTIONS -ne 'true' -and
            $env:TF_BUILD -ne 'True'
    }
    catch {
        return $false
    }
}

function Write-DotfilesProgressHeader {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Title,

        [Parameter()]
        [string] $Detail
    )

    Write-Host ''
    Write-Host $Title

    if (-not [string]::IsNullOrWhiteSpace($Detail)) {
        Write-Host $Detail
    }
}

function Write-DotfilesProgressStepStart {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $State,

        [Parameter(Mandatory = $true)]
        [string] $Id,

        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter()]
        [string] $Action = 'processing'
    )

    $State.Index = [Math]::Min($State.Index + 1, $State.Total)
    $prefix = '[{0}/{1}]' -f $State.Index, $State.Total
    $status = "$prefix $Id - $Action"

    if (-not [string]::IsNullOrWhiteSpace($Name) -and $Name -ne $Id) {
        $status = "$status ($Name)"
    }

    Write-Host $status

    if (Test-DotfilesProgressInteractive) {
        $percent = if ($State.Total -le 0) { 0 } else { [int](($State.Index - 1) * 100 / $State.Total) }
        Write-Progress -Activity $State.Activity -Status "$Id - $Action" -PercentComplete $percent
    }
}

function Write-DotfilesProgressStepResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $State,

        [Parameter(Mandatory = $true)]
        [object] $Result
    )

    $prefix = '[{0}/{1}]' -f $State.Index, $State.Total
    $line = "$prefix $($Result.Id) - $($Result.Status)"

    if (-not [string]::IsNullOrWhiteSpace($Result.Detail)) {
        $line = "$line - $($Result.Detail)"
    }

    Write-Host $line

    if (Test-DotfilesProgressInteractive) {
        $percent = if ($State.Total -le 0) { 100 } else { [int]($State.Index * 100 / $State.Total) }
        Write-Progress -Activity $State.Activity -Status "$($Result.Id) - $($Result.Status)" -PercentComplete $percent
    }
}

function Complete-DotfilesProgress {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $State
    )

    if (Test-DotfilesProgressInteractive) {
        Write-Progress -Activity $State.Activity -Completed
    }
}

function Write-DotfilesProgressSummary {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object[]] $Results,

        [Parameter()]
        [string] $Title = 'Summary'
    )

    $groups = @(
        $Results |
            Group-Object -Property Status |
            Sort-Object Name |
            ForEach-Object { "$($_.Name): $($_.Count)" }
    )

    Write-Host ''
    Write-Host $Title

    if ($groups.Count -eq 0) {
        Write-Host 'No results.'
        return
    }

    Write-Host ($groups -join ', ')
}
