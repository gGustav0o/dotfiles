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

function Get-DotfilesResultTableValue {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Result,

        [Parameter(Mandatory = $true)]
        [string] $Column
    )

    $property = $Result.PSObject.Properties[$Column]

    if ($null -eq $property -or $null -eq $property.Value) {
        return ''
    }

    return ([string] $property.Value) -replace '[\r\n\t]+', ' ' -replace ' {2,}', ' '
}

function Get-DotfilesResultTableMaxWidth {
    [CmdletBinding()]
    param()

    if ($env:DOTFILES_TABLE_WIDTH -match '^\d+$') {
        return [Math]::Max([int] $env:DOTFILES_TABLE_WIDTH, 40)
    }

    $widths = New-Object System.Collections.Generic.List[int]

    try {
        if ($Host.UI.RawUI.WindowSize.Width -gt 0) {
            $widths.Add($Host.UI.RawUI.WindowSize.Width)
        }
    }
    catch {
    }

    try {
        if ($Host.UI.RawUI.BufferSize.Width -gt 0) {
            $widths.Add($Host.UI.RawUI.BufferSize.Width)
        }
    }
    catch {
    }

    try {
        if (-not [Console]::IsOutputRedirected -and [Console]::WindowWidth -gt 0) {
            $widths.Add([Console]::WindowWidth)
        }
    }
    catch {
    }

    try {
        if (-not [Console]::IsOutputRedirected -and [Console]::BufferWidth -gt 0) {
            $widths.Add([Console]::BufferWidth)
        }
    }
    catch {
    }

    if ($widths.Count -eq 0) {
        return 96
    }

    $measuredWidth = ($widths | Measure-Object -Minimum).Minimum

    return [Math]::Max([Math]::Min($measuredWidth - 4, 116), 40)
}

function Format-DotfilesResultTableCell {
    [CmdletBinding()]
    param(
        [Parameter()]
        [string] $Value = '',

        [Parameter(Mandatory = $true)]
        [int] $Width
    )

    if ($Width -le 0) {
        return ''
    }

    if ($Value.Length -le $Width) {
        return $Value.PadRight($Width)
    }

    if ($Width -le 3) {
        return $Value.Substring(0, $Width)
    }

    return ($Value.Substring(0, $Width - 3) + '...')
}

function Write-DotfilesResultTable {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object[]] $Results,

        [Parameter(Mandatory = $true)]
        [string[]] $Columns,

        [Parameter()]
        [string] $StatusColumn = 'Status',

        [Parameter()]
        [string[]] $ErrorStatuses = @('error'),

        [Parameter()]
        [System.ConsoleColor] $ErrorForegroundColor = [System.ConsoleColor]::Red,

        [Parameter()]
        [hashtable] $StatusForegroundColors = @{},

        [Parameter()]
        [int] $MaxWidth = (Get-DotfilesResultTableMaxWidth)
    )

    if ($Columns.Count -eq 0) {
        return
    }

    $foregroundColors = @{}

    foreach ($status in $ErrorStatuses) {
        $foregroundColors[$status] = $ErrorForegroundColor
    }

    foreach ($status in $StatusForegroundColors.Keys) {
        $foregroundColors[$status] = $StatusForegroundColors[$status]
    }

    $rows = @(
        foreach ($result in $Results) {
            $row = [ordered]@{}

            foreach ($column in $Columns) {
                $row[$column] = Get-DotfilesResultTableValue -Result $result -Column $column
            }

            [pscustomobject] $row
        }
    )

    $widths = [ordered]@{}

    foreach ($column in $Columns) {
        $columnWidth = $column.Length

        foreach ($row in $rows) {
            $value = [string] $row.PSObject.Properties[$column].Value
            $columnWidth = [Math]::Max($columnWidth, $value.Length)
        }

        $widths[$column] = $columnWidth
    }

    $separatorWidth = 2 * [Math]::Max($Columns.Count - 1, 0)
    $targetWidth = [Math]::Max($MaxWidth, 40)
    $currentWidth = $separatorWidth

    foreach ($column in $Columns) {
        $currentWidth += $widths[$column]
    }

    if ($currentWidth -gt $targetWidth) {
        $overflow = $currentWidth - $targetWidth
        $preferredMinimumWidths = @{
            Id     = 10
            Name   = 16
            Kind   = 6
            Role   = 6
            Status = 6
            Detail = 16
        }

        for ($columnIndex = $Columns.Count - 1; $columnIndex -ge 0; $columnIndex--) {
            $column = $Columns[$columnIndex]

            if ($overflow -le 0) {
                break
            }

            $preferredMinimumWidth = if ($preferredMinimumWidths.ContainsKey($column)) {
                $preferredMinimumWidths[$column]
            }
            else {
                4
            }
            $minimumWidth = [Math]::Min($widths[$column], $preferredMinimumWidth)
            $availableShrink = $widths[$column] - $minimumWidth

            if ($availableShrink -le 0) {
                continue
            }

            $shrink = [Math]::Min($availableShrink, $overflow)
            $widths[$column] -= $shrink
            $overflow -= $shrink
        }

        for ($columnIndex = $Columns.Count - 1; $columnIndex -ge 0; $columnIndex--) {
            $column = $Columns[$columnIndex]

            if ($overflow -le 0) {
                break
            }

            $minimumWidth = [Math]::Min($widths[$column], 4)
            $availableShrink = $widths[$column] - $minimumWidth

            if ($availableShrink -le 0) {
                continue
            }

            $shrink = [Math]::Min($availableShrink, $overflow)
            $widths[$column] -= $shrink
            $overflow -= $shrink
        }
    }

    $formatLine = {
        param([object] $Row)

        $parts = @(
            foreach ($column in $Columns) {
                $value = [string] $Row.PSObject.Properties[$column].Value
                Format-DotfilesResultTableCell -Value $value -Width $widths[$column]
            }
        )

        return ($parts -join '  ').TrimEnd()
    }

    $header = [pscustomobject] ([ordered]@{})
    foreach ($column in $Columns) {
        $header | Add-Member -NotePropertyName $column -NotePropertyValue $column
    }

    $separator = [pscustomobject] ([ordered]@{})
    foreach ($column in $Columns) {
        $separator | Add-Member -NotePropertyName $column -NotePropertyValue ('-' * $widths[$column])
    }

    Write-Host (& $formatLine $header)
    Write-Host (& $formatLine $separator)

    foreach ($row in $rows) {
        $line = & $formatLine $row
        $status = if ($row.PSObject.Properties[$StatusColumn]) {
            [string] $row.PSObject.Properties[$StatusColumn].Value
        }
        else {
            ''
        }

        if ($foregroundColors.ContainsKey($status)) {
            Write-Host $line -ForegroundColor $foregroundColors[$status]
        }
        else {
            Write-Host $line
        }
    }
}
