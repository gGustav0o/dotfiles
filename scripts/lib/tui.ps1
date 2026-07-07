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

    $consoleSize = Get-DotfilesTuiConsoleSize
    $frameHeight = 0

    foreach ($name in @($FrameSet.Names)) {
        $frameHeight = [Math]::Max($frameHeight, @($FrameSet.Frames[$name]).Count)
    }

    $renderHeight = [Math]::Min($consoleSize.Height - 2, [Math]::Max([Math]::Max(18, $frameHeight + 5), $LogLimit + 10))
    $rightWidth = [Math]::Max(40, $consoleSize.Width - $LeftWidth - 5)

    return [pscustomobject]@{
        FrameSet     = $FrameSet
        Title        = $Title
        Total        = $Total
        Index        = 0
        LeftWidth    = $LeftWidth
        RightWidth   = $rightWidth
        RenderHeight = $renderHeight
        LogLimit     = $LogLimit
        LoopFrames   = @(
            'loop-1', 'loop-13', 'loop-2', 'loop-3', 'loop-14', 'loop-4',
            'loop-5', 'loop-15', 'loop-6', 'loop-16', 'loop-7', 'loop-17',
            'loop-8', 'loop-18', 'loop-9', 'loop-10', 'loop-19', 'loop-11',
            'loop-20', 'loop-12', 'loop-20', 'loop-11', 'loop-19', 'loop-10',
            'loop-9', 'loop-18', 'loop-8', 'loop-17', 'loop-7', 'loop-16',
            'loop-6', 'loop-15', 'loop-5', 'loop-4', 'loop-14', 'loop-3',
            'loop-2', 'loop-13'
        )
        LoopIndex    = 0
        HasRendered  = $false
        CurrentId    = ''
        CurrentName  = ''
        CurrentState = 'idle'
        Lines        = New-Object System.Collections.Generic.List[string]
        Results      = New-Object System.Collections.Generic.List[object]
    }
}

function Get-DotfilesTuiNextLoopFrameName {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $State
    )

    if ($State.LoopFrames.Count -eq 0) {
        return 'loop-2'
    }

    $frameName = $State.LoopFrames[$State.LoopIndex % $State.LoopFrames.Count]
    $State.LoopIndex++
    return $frameName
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
    $leftWidth = $State.LeftWidth
    $rightWidth = $State.RightWidth
    $height = $State.RenderHeight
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

    $rightLines.Add("Current: $($State.CurrentId)")
    $rightLines.Add("Name: $($State.CurrentName)")
    $rightLines.Add("State: $($State.CurrentState)")
    $rightLines.Add('')
    $rightLines.Add('Log')

    $logLines = @($State.Lines.ToArray())

    for ($logIndex = 0; $logIndex -lt $State.LogLimit; $logIndex++) {
        if ($logIndex -lt $logLines.Count) {
            $rightLines.Add("> $($logLines[$logIndex])")
        }
        else {
            $rightLines.Add('')
        }
    }

    $rightLines.Add('')
    $rightLines.Add('Summary')

    if ($summary.Count -gt 0) {
        $rightLines.Add(($summary -join ', '))
    }
    else {
        $rightLines.Add('')
    }

    if ($State.HasRendered) {
        Write-Host -NoNewline ('{0}[H' -f $escape)
    }
    else {
        Write-Host -NoNewline ('{0}[2J{0}[H' -f $escape)
        $State.HasRendered = $true
    }

    for ($row = 0; $row -lt $height; $row++) {
        $frameIndex = $row - $frameTop
        $leftText = if ($frameIndex -ge 0 -and $frameIndex -lt $frame.Count) { $frame[$frameIndex] } else { '' }
        $rightText = if ($row -lt $rightLines.Count) { $rightLines[$row] } else { '' }

        $left = Format-DotfilesTuiLine -Text $leftText -Width $leftWidth
        $right = Format-DotfilesTuiLine -Text $rightText -Width $rightWidth

        Write-Host "$left │ $right"
    }
}

function New-DotfilesTuiAmbientState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $FrameSet,

        [Parameter(Mandatory = $true)]
        [string] $Title,

        [Parameter()]
        [int] $LeftWidth = 42,

        [Parameter()]
        [int] $RightLineLimit = 18
    )

    $consoleSize = Get-DotfilesTuiConsoleSize
    $frameHeight = 0

    foreach ($name in @($FrameSet.Names)) {
        $frameHeight = [Math]::Max($frameHeight, @($FrameSet.Frames[$name]).Count)
    }

    $renderHeight = [Math]::Min($consoleSize.Height - 2, [Math]::Max([Math]::Max(18, $frameHeight + 5), $RightLineLimit + 4))
    $rightWidth = [Math]::Max(40, $consoleSize.Width - $LeftWidth - 5)

    return [pscustomobject]@{
        FrameSet       = $FrameSet
        Title          = $Title
        LeftWidth      = $LeftWidth
        RightWidth     = $rightWidth
        RenderHeight   = $renderHeight
        RightLineLimit = $RightLineLimit
        LoopFrames     = @(
            'loop-1', 'loop-13', 'loop-2', 'loop-3', 'loop-14', 'loop-4',
            'loop-5', 'loop-15', 'loop-6', 'loop-16', 'loop-7', 'loop-17',
            'loop-8', 'loop-18', 'loop-9', 'loop-10', 'loop-19', 'loop-11',
            'loop-20', 'loop-12', 'loop-20', 'loop-11', 'loop-19', 'loop-10',
            'loop-9', 'loop-18', 'loop-8', 'loop-17', 'loop-7', 'loop-16',
            'loop-6', 'loop-15', 'loop-5', 'loop-4', 'loop-14', 'loop-3',
            'loop-2', 'loop-13'
        )
        LoopIndex      = 0
        HasRendered    = $false
    }
}

function Render-DotfilesTuiAmbient {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $State,

        [Parameter()]
        [string[]] $RightLines = @(),

        [Parameter()]
        [string] $FrameName
    )

    if ([string]::IsNullOrWhiteSpace($FrameName)) {
        $FrameName = Get-DotfilesTuiNextLoopFrameName -State $State
    }

    $frame = @(Get-DotfilesTuiFrame -FrameSet $State.FrameSet -Name $FrameName)
    $leftWidth = $State.LeftWidth
    $rightWidth = $State.RightWidth
    $height = $State.RenderHeight
    $frameTop = [Math]::Max(0, [Math]::Floor(($height - $frame.Count) / 2))
    $escape = [char] 27
    $rightPanel = New-Object System.Collections.Generic.List[string]

    $rightPanel.Add($State.Title)
    $rightPanel.Add('')

    foreach ($line in @($RightLines | Select-Object -First $State.RightLineLimit)) {
        $rightPanel.Add($line)
    }

    if ($State.HasRendered) {
        Write-Host -NoNewline ('{0}[H' -f $escape)
    }
    else {
        Write-Host -NoNewline ('{0}[2J{0}[H' -f $escape)
        $State.HasRendered = $true
    }

    for ($row = 0; $row -lt $height; $row++) {
        $frameIndex = $row - $frameTop
        $leftText = if ($frameIndex -ge 0 -and $frameIndex -lt $frame.Count) { $frame[$frameIndex] } else { '' }
        $rightText = if ($row -lt $rightPanel.Count) { $rightPanel[$row] } else { '' }

        $left = Format-DotfilesTuiLine -Text $leftText -Width $leftWidth
        $right = Format-DotfilesTuiLine -Text $rightText -Width $rightWidth

        Write-Host "$left │ $right"
    }
}

function Invoke-DotfilesTuiStepOperation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $State,

        [Parameter(Mandatory = $true)]
        [object] $Extension,

        [Parameter(Mandatory = $true)]
        [scriptblock] $Operation,

        [Parameter()]
        [object[]] $ArgumentList = @(),

        [Parameter()]
        [string] $Action = 'checking',

        [Parameter()]
        [ValidateRange(25, 2000)]
        [int] $TickMs = 130
    )

    Start-DotfilesTuiStep -State $State -Extension $Extension -Action $Action

    if ($null -eq (Get-Command Start-ThreadJob -ErrorAction SilentlyContinue)) {
        return @(& $Operation @ArgumentList)
    }

    $job = Start-ThreadJob -ScriptBlock $Operation -ArgumentList $ArgumentList

    try {
        while ($job.State -eq 'NotStarted' -or $job.State -eq 'Running') {
            Start-Sleep -Milliseconds $TickMs

            if ($job.State -ne 'NotStarted' -and $job.State -ne 'Running') {
                break
            }

            Render-DotfilesTui -State $State -FrameName (Get-DotfilesTuiNextLoopFrameName -State $State)
        }

        return @(Receive-Job -Job $job -ErrorAction Stop)
    }
    finally {
        Remove-Job -Job $job -Force -ErrorAction SilentlyContinue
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
