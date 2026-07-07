Set-StrictMode -Version Latest

function Test-DotfilesTuiSupported {
    [CmdletBinding()]
    param(
        [Parameter()]
        [int] $MinimumWidth = 100,

        [Parameter()]
        [int] $MinimumHeight = 28
    )

    try {
        if (-not [Environment]::UserInteractive) {
            return $false
        }

        if ([Console]::IsOutputRedirected) {
            return $false
        }

        if ($env:CI -eq 'true' -or $env:GITHUB_ACTIONS -eq 'true' -or $env:TF_BUILD -eq 'True') {
            return $false
        }

        return [Console]::WindowWidth -ge $MinimumWidth -and [Console]::WindowHeight -ge $MinimumHeight
    }
    catch {
        return $false
    }
}

function Get-DotfilesDisplayWidth {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowEmptyString()]
        [string] $Text = ''
    )

    $width = 0

    foreach ($char in $Text.ToCharArray()) {
        $codePoint = [int] $char

        if (
            ($codePoint -ge 0x1100 -and $codePoint -le 0x11FF) -or
            ($codePoint -ge 0x2E80 -and $codePoint -le 0xA4CF) -or
            ($codePoint -ge 0xAC00 -and $codePoint -le 0xD7A3) -or
            ($codePoint -ge 0xF900 -and $codePoint -le 0xFAFF) -or
            ($codePoint -ge 0xFE10 -and $codePoint -le 0xFE19) -or
            ($codePoint -ge 0xFE30 -and $codePoint -le 0xFE6F) -or
            ($codePoint -ge 0xFF00 -and $codePoint -le 0xFF60) -or
            ($codePoint -ge 0xFFE0 -and $codePoint -le 0xFFE6)
        ) {
            $width += 2
        }
        else {
            $width += 1
        }
    }

    return $width
}

function Format-DotfilesTuiLine {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowEmptyString()]
        [string] $Text = '',

        [Parameter(Mandatory = $true)]
        [int] $Width
    )

    $line = if ($null -eq $Text) { '' } else { $Text }
    $displayWidth = Get-DotfilesDisplayWidth -Text $line

    while ($displayWidth -gt $Width -and $line.Length -gt 0) {
        $line = $line.Substring(0, $line.Length - 1)
        $displayWidth = Get-DotfilesDisplayWidth -Text $line
    }

    if ($displayWidth -lt $Width) {
        return $line + (' ' * ($Width - $displayWidth))
    }

    return $line
}

function Get-DotfilesTuiConsoleSize {
    [CmdletBinding()]
    param()

    try {
        return [pscustomobject]@{
            Width  = [Console]::WindowWidth
            Height = [Console]::WindowHeight
        }
    }
    catch {
        return [pscustomobject]@{
            Width  = 120
            Height = 32
        }
    }
}

function Read-DotfilesTuiFrameSet {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    $fullPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)

    if (-not (Test-Path -LiteralPath $fullPath)) {
        throw "TUI frame asset is missing: $fullPath"
    }

    $frames = [ordered]@{}
    $currentName = $null
    $currentLines = New-Object System.Collections.Generic.List[string]

    foreach ($line in Get-Content -LiteralPath $fullPath -ErrorAction Stop) {
        if ($line -match '^\[frame\s+(?<name>[A-Za-z0-9_.-]+)\]$') {
            if ($null -ne $currentName) {
                $frames[$currentName] = @($currentLines.ToArray())
                $currentLines.Clear()
            }

            $currentName = $Matches.name
            continue
        }

        if ($null -ne $currentName) {
            $currentLines.Add($line)
        }
    }

    if ($null -ne $currentName) {
        $frames[$currentName] = @($currentLines.ToArray())
    }

    if ($frames.Count -eq 0) {
        throw "TUI frame asset does not contain any [frame name] sections: $fullPath"
    }

    return [pscustomobject]@{
        Path   = $fullPath
        Frames = $frames
        Names  = @($frames.Keys)
    }
}

function Get-DotfilesTuiFrame {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $FrameSet,

        [Parameter()]
        [string] $Name
    )

    if (-not [string]::IsNullOrWhiteSpace($Name) -and $FrameSet.Frames.Contains($Name)) {
        return @($FrameSet.Frames[$Name])
    }

    return @($FrameSet.Frames[$FrameSet.Names[0]])
}

function New-DotfilesTuiState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $FrameSet,

        [Parameter(Mandatory = $true)]
        [string] $Title,

        [Parameter(Mandatory = $true)]
        [int] $Total,

        [Parameter()]
        [int] $LeftWidth = 42,

        [Parameter()]
        [int] $LogLimit = 14
    )

    return [pscustomobject]@{
        FrameSet     = $FrameSet
        Title        = $Title
        Total        = $Total
        Index        = 0
        LeftWidth    = $LeftWidth
        LogLimit     = $LogLimit
        CurrentId    = ''
        CurrentName  = ''
        CurrentState = 'idle'
        Lines        = New-Object System.Collections.Generic.List[string]
        Results      = New-Object System.Collections.Generic.List[object]
    }
}

function Add-DotfilesTuiLogLine {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $State,

        [Parameter(Mandatory = $true)]
        [string] $Line
    )

    $State.Lines.Add($Line)

    while ($State.Lines.Count -gt $State.LogLimit) {
        $State.Lines.RemoveAt(0)
    }
}

function Get-DotfilesTuiFrameNameForStatus {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowEmptyString()]
        [string] $Status
    )

    switch ($Status) {
        'exists' { return 'exists' }
        'installed' { return 'success' }
        'would-install' { return 'loop-4' }
        'disabled' { return 'idle-1' }
        'error' { return 'failed' }
        'manual' { return 'loop-3' }
        default { return 'loop-2' }
    }
}

function Render-DotfilesTui {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $State,

        [Parameter()]
        [string] $FrameName = 'idle-1'
    )

    $frame = @(Get-DotfilesTuiFrame -FrameSet $State.FrameSet -Name $FrameName)
    $consoleSize = Get-DotfilesTuiConsoleSize
    $leftWidth = $State.LeftWidth
    $rightWidth = [Math]::Max(40, $consoleSize.Width - $leftWidth - 5)
    $height = [Math]::Min($consoleSize.Height - 2, [Math]::Max(18, $frame.Count + 5))
    $frameTop = [Math]::Max(0, [Math]::Floor(($height - $frame.Count) / 2))
    $escape = [char] 27

    $summary = @(
        @($State.Results.ToArray()) |
            Group-Object -Property Status |
            Sort-Object Name |
            ForEach-Object { "$($_.Name): $($_.Count)" }
    )

    $rightLines = New-Object System.Collections.Generic.List[string]
    $rightLines.Add($State.Title)
    $rightLines.Add(('Step: {0} / {1}' -f $State.Index, $State.Total))

    if (-not [string]::IsNullOrWhiteSpace($State.CurrentId)) {
        $rightLines.Add("Current: $($State.CurrentId)")
    }

    if (-not [string]::IsNullOrWhiteSpace($State.CurrentName) -and $State.CurrentName -ne $State.CurrentId) {
        $rightLines.Add("Name: $($State.CurrentName)")
    }

    $rightLines.Add("State: $($State.CurrentState)")
    $rightLines.Add('')
    $rightLines.Add('Log')

    foreach ($line in @($State.Lines.ToArray())) {
        $rightLines.Add("> $line")
    }

    if ($summary.Count -gt 0) {
        $rightLines.Add('')
        $rightLines.Add('Summary')
        $rightLines.Add(($summary -join ', '))
    }

    Write-Host -NoNewline ('{0}[2J{0}[H' -f $escape)

    for ($row = 0; $row -lt $height; $row++) {
        $frameIndex = $row - $frameTop
        $leftText = if ($frameIndex -ge 0 -and $frameIndex -lt $frame.Count) { $frame[$frameIndex] } else { '' }
        $rightText = if ($row -lt $rightLines.Count) { $rightLines[$row] } else { '' }

        $left = Format-DotfilesTuiLine -Text $leftText -Width $leftWidth
        $right = Format-DotfilesTuiLine -Text $rightText -Width $rightWidth

        Write-Host "$left │ $right"
    }
}

function Start-DotfilesTuiStep {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $State,

        [Parameter(Mandatory = $true)]
        [object] $Extension,

        [Parameter()]
        [string] $Action = 'checking'
    )

    $State.Index = [Math]::Min($State.Index + 1, $State.Total)
    $State.CurrentId = $Extension.id
    $State.CurrentName = $Extension.name
    $State.CurrentState = $Action
    Add-DotfilesTuiLogLine -State $State -Line ("{0} - {1}" -f $Extension.id, $Action)
    Render-DotfilesTui -State $State -FrameName 'loop-2'
}

function Complete-DotfilesTuiStep {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $State,

        [Parameter(Mandatory = $true)]
        [object] $Result
    )

    $State.CurrentId = $Result.Id
    $State.CurrentName = $Result.Name
    $State.CurrentState = $Result.Status
    $State.Results.Add($Result)
    Add-DotfilesTuiLogLine -State $State -Line ("{0} - {1}" -f $Result.Id, $Result.Status)
    Render-DotfilesTui -State $State -FrameName (Get-DotfilesTuiFrameNameForStatus -Status $Result.Status)
}

function Complete-DotfilesTui {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $State
    )

    $State.CurrentState = 'complete'
    Add-DotfilesTuiLogLine -State $State -Line 'complete'
    Render-DotfilesTui -State $State -FrameName 'success'
}
