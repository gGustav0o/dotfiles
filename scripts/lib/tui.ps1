Set-StrictMode -Version Latest

function Test-DotfilesTuiSupported {
    [CmdletBinding()]
    param(
        [Parameter()]
        [int] $MinimumWidth = 64,

        [Parameter()]
        [int] $MinimumHeight = 20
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

function New-DotfilesTuiTextStyle {
    [CmdletBinding()]
    param(
        [Parameter()]
        [string] $Foreground,

        [Parameter()]
        [string] $Background,

        [Parameter()]
        [switch] $Bold,

        [Parameter()]
        [switch] $Dim
    )

    return [pscustomobject]@{
        Foreground = $Foreground
        Background = $Background
        Bold       = [bool] $Bold
        Dim        = [bool] $Dim
    }
}

function Get-DotfilesTuiObjectProperty {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [object] $Object,

        [Parameter(Mandatory = $true)]
        [string] $Name
    )

    if ($null -eq $Object) {
        return $null
    }

    $property = $Object.PSObject.Properties[$Name]

    if ($null -eq $property) {
        return $null
    }

    return $property.Value
}

function Convert-DotfilesTuiHexColorToAnsi {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidatePattern('^#[0-9A-Fa-f]{6}$')]
        [string] $Color,

        [Parameter(Mandatory = $true)]
        [ValidateSet('Foreground', 'Background')]
        [string] $Target
    )

    $prefix = if ($Target -eq 'Foreground') { '38' } else { '48' }
    $red = [Convert]::ToInt32($Color.Substring(1, 2), 16)
    $green = [Convert]::ToInt32($Color.Substring(3, 2), 16)
    $blue = [Convert]::ToInt32($Color.Substring(5, 2), 16)

    return "$prefix;2;$red;$green;$blue"
}

function Convert-DotfilesTuiStyleToAnsi {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [object] $Style
    )

    if ($null -eq $Style) {
        return ''
    }

    $codes = New-Object System.Collections.Generic.List[string]
    $foreground = Get-DotfilesTuiObjectProperty -Object $Style -Name 'Foreground'
    $background = Get-DotfilesTuiObjectProperty -Object $Style -Name 'Background'
    $bold = Get-DotfilesTuiObjectProperty -Object $Style -Name 'Bold'
    $dim = Get-DotfilesTuiObjectProperty -Object $Style -Name 'Dim'

    if ($bold) {
        $codes.Add('1')
    }

    if ($dim) {
        $codes.Add('2')
    }

    if (-not [string]::IsNullOrWhiteSpace($foreground)) {
        $codes.Add((Convert-DotfilesTuiHexColorToAnsi -Color $foreground -Target 'Foreground'))
    }

    if (-not [string]::IsNullOrWhiteSpace($background)) {
        $codes.Add((Convert-DotfilesTuiHexColorToAnsi -Color $background -Target 'Background'))
    }

    if ($codes.Count -eq 0) {
        return ''
    }

    $escape = [char] 27
    return "$escape[$($codes -join ';')m"
}

function Format-DotfilesTuiStyledText {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowEmptyString()]
        [string] $Text = '',

        [Parameter()]
        [AllowNull()]
        [object] $Style
    )

    $ansi = Convert-DotfilesTuiStyleToAnsi -Style $Style

    if ([string]::IsNullOrEmpty($ansi)) {
        return $Text
    }

    $escape = [char] 27
    return "$ansi$Text$escape[0m"
}

function Hide-DotfilesTuiCursor {
    [CmdletBinding()]
    param()

    try {
        if ([Console]::IsOutputRedirected) {
            return
        }

        $escape = [char] 27
        Write-Host -NoNewline ('{0}[?25l' -f $escape)
    }
    catch {
        return
    }
}

function Show-DotfilesTuiCursor {
    [CmdletBinding()]
    param()

    try {
        if ([Console]::IsOutputRedirected) {
            return
        }

        $escape = [char] 27
        Write-Host -NoNewline ('{0}[?25h' -f $escape)
    }
    catch {
        return
    }
}

function Get-DotfilesTuiFrameStyle {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $State
    )

    $theme = Get-DotfilesTuiObjectProperty -Object $State -Name 'Theme'

    if ($null -eq $theme) {
        return $null
    }

    $framePulseValue = Get-DotfilesTuiObjectProperty -Object $theme -Name 'FramePulse'
    $framePulse = if ($null -eq $framePulseValue) { @() } else { @($framePulseValue) }

    if ($framePulse.Count -gt 0) {
        $pulseIndexValue = Get-DotfilesTuiObjectProperty -Object $State -Name 'PulseIndex'
        $pulseIndex = if ($null -eq $pulseIndexValue) { $State.LoopIndex } else { [int] $pulseIndexValue }
        $index = if ($pulseIndex -le 0) { 0 } else { ($pulseIndex - 1) % $framePulse.Count }
        return New-DotfilesTuiTextStyle -Foreground $framePulse[$index]
    }

    return Get-DotfilesTuiObjectProperty -Object $theme -Name 'Frame'
}

function Step-DotfilesTuiFramePulse {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $State
    )

    $pulseIndex = Get-DotfilesTuiObjectProperty -Object $State -Name 'PulseIndex'

    if ($null -eq $pulseIndex) {
        return
    }

    $State.PulseIndex = [int] $pulseIndex + 1
}

function Get-DotfilesTuiFrameLineStyle {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $State,

        [Parameter()]
        [AllowEmptyString()]
        [string] $FrameName = '',

        [Parameter(Mandatory = $true)]
        [int] $FrameIndex
    )

    $theme = Get-DotfilesTuiObjectProperty -Object $State -Name 'Theme'

    if ($null -eq $theme) {
        return $null
    }

    if ($FrameIndex -ge 10 -and $FrameIndex -le 13) {
        if ($FrameName -eq 'success') {
            return Get-DotfilesTuiObjectProperty -Object $theme -Name 'Success'
        }

        if ($FrameName -eq 'failed') {
            return Get-DotfilesTuiObjectProperty -Object $theme -Name 'Failed'
        }
    }

    return Get-DotfilesTuiFrameStyle -State $State
}

function Get-DotfilesTuiAmbientRightStyle {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $State,

        [Parameter()]
        [AllowEmptyString()]
        [string] $Line = '',

        [Parameter(Mandatory = $true)]
        [int] $Row
    )

    $theme = Get-DotfilesTuiObjectProperty -Object $State -Name 'Theme'

    if ($null -eq $theme) {
        return $null
    }

    $resolver = Get-DotfilesTuiObjectProperty -Object $theme -Name 'GetRightStyle'

    if ($null -ne $resolver) {
        $resolvedStyle = & $resolver $Line $Row $State $theme
        return $resolvedStyle
    }

    if ($Row -eq 0) {
        return Get-DotfilesTuiObjectProperty -Object $theme -Name 'Title'
    }

    return Get-DotfilesTuiObjectProperty -Object $theme -Name 'Right'
}

function New-DotfilesTuiObsidianRitualTheme {
    [CmdletBinding()]
    param()

    $muted = New-DotfilesTuiTextStyle -Foreground '#6b6078' -Dim
    $right = New-DotfilesTuiTextStyle -Foreground '#c9c2d3'
    $accent = New-DotfilesTuiTextStyle -Foreground '#c77dff'
    $bright = New-DotfilesTuiTextStyle -Foreground '#dda0ff' -Bold
    $cyan = New-DotfilesTuiTextStyle -Foreground '#73f4e2'
    $seal = New-DotfilesTuiTextStyle -Foreground '#8fbcff'
    $ember = New-DotfilesTuiTextStyle -Foreground '#ff9f43'
    $success = New-DotfilesTuiTextStyle -Foreground '#9be66f' -Bold
    $failed = New-DotfilesTuiTextStyle -Foreground '#ff6b86' -Bold

    return [pscustomobject]@{
        FramePulse   = @(
            '#493664'
            '#6b4b91'
            '#8f5fd1'
            '#c77dff'
            '#dda0ff'
            '#73f4e2'
            '#dda0ff'
            '#8f5fd1'
            '#6b4b91'
        )
        Divider      = New-DotfilesTuiTextStyle -Foreground '#493664' -Dim
        Title        = $bright
        Right        = $right
        Muted        = $muted
        Accent       = $accent
        Cyan         = $cyan
        Seal         = $seal
        Ember        = $ember
        Success      = $success
        Failed       = $failed
        GetRightStyle = {
            param(
                [string] $Line,
                [int] $Row,
                [object] $State,
                [object] $Theme
            )

            if ($Row -eq 0) {
                return $Theme.Title
            }

            if ([string]::IsNullOrWhiteSpace($Line)) {
                return $Theme.Muted
            }

            if ($Line.StartsWith('::')) {
                return $Theme.Accent
            }

            if ($Line -match '^\s') {
                return $Theme.Muted
            }

            if ($Line -match '\b(error|failed|fail)\b') {
                return $Theme.Failed
            }

            if ($Line.StartsWith('>')) {
                return $Theme.Cyan
            }

            if ($Line -match '\b(OPEN|SEALED)\b') {
                return $Theme.Seal
            }

            if ($Line -match '\b(flare|crown|BurnWithoutSmoke|noiseless-fire)\b') {
                return $Theme.Ember
            }

            if ($Line -match '\b(exists|installed|complete|success|would-install|would-link)\b') {
                return $Theme.Seal
            }

            if ($Line -match '^(Step|Current|Name|State|Log|Summary):?') {
                return $Theme.Accent
            }

            return $Theme.Right
        }
    }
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

function Get-DotfilesTuiLoopFrameNames {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $FrameSet
    )

    return @($FrameSet.Names | Where-Object { $_ -match '^loop-' })
}

function Get-DotfilesTuiFrameSetMetrics {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $FrameSet
    )

    $maxWidth = 0
    $maxHeight = 0

    foreach ($name in @($FrameSet.Names)) {
        $lines = @($FrameSet.Frames[$name])
        $maxHeight = [Math]::Max($maxHeight, $lines.Count)

        foreach ($line in $lines) {
            $maxWidth = [Math]::Max($maxWidth, (Get-DotfilesDisplayWidth -Text $line))
        }
    }

    return [pscustomobject]@{
        MaxWidth  = $maxWidth
        MaxHeight = $maxHeight
    }
}

function Resolve-DotfilesTuiLayout {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $FrameSet,

        [Parameter()]
        [ValidateSet('Auto', 'Full', 'Compact')]
        [string] $Layout = 'Auto',

        [Parameter()]
        [ValidateSet('Progress', 'Ambient')]
        [string] $Kind = 'Progress',

        [Parameter()]
        [int] $LeftWidth = 0,

        [Parameter()]
        [int] $LineLimit = 0
    )

    $consoleSize = Get-DotfilesTuiConsoleSize
    $metrics = Get-DotfilesTuiFrameSetMetrics -FrameSet $FrameSet
    $resolvedLayout = if ($Layout -eq 'Auto') {
        if ($consoleSize.Width -ge 100 -and $consoleSize.Height -ge 28) {
            'Full'
        }
        else {
            'Compact'
        }
    }
    else {
        $Layout
    }

    $defaultLeftWidth = if ($resolvedLayout -eq 'Full') {
        42
    }
    else {
        [Math]::Max(28, $metrics.MaxWidth + 4)
    }
    $resolvedLeftWidth = if ($LeftWidth -gt 0) { $LeftWidth } else { $defaultLeftWidth }

    $rightMinimumWidth = if ($resolvedLayout -eq 'Full') { 40 } else { 28 }
    $rightWidth = [Math]::Max($rightMinimumWidth, $consoleSize.Width - $resolvedLeftWidth - 5)

    $defaultLineLimit = if ($Kind -eq 'Ambient') {
        if ($resolvedLayout -eq 'Full') { 18 } else { 12 }
    }
    else {
        if ($resolvedLayout -eq 'Full') { 14 } else { 8 }
    }
    $resolvedLineLimit = if ($LineLimit -gt 0) { $LineLimit } else { $defaultLineLimit }

    $minimumContentHeight = if ($resolvedLayout -eq 'Full') { 18 } else { 16 }
    $lineOverhead = if ($Kind -eq 'Ambient') { 4 } else { 10 }
    $availableHeight = [Math]::Max($consoleSize.Height - 2, 1)
    $desiredHeight = [Math]::Max(
        [Math]::Max($minimumContentHeight, $metrics.MaxHeight + 5),
        $resolvedLineLimit + $lineOverhead
    )

    return [pscustomobject]@{
        Name         = $resolvedLayout
        LeftWidth    = $resolvedLeftWidth
        RightWidth   = $rightWidth
        RenderHeight = [Math]::Min($availableHeight, $desiredHeight)
        LineLimit    = $resolvedLineLimit
    }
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
        [ValidateSet('Auto', 'Full', 'Compact')]
        [string] $Layout = 'Auto',

        [Parameter()]
        [int] $LeftWidth = 0,

        [Parameter()]
        [int] $LogLimit = 0,

        [Parameter()]
        [AllowNull()]
        [object] $Theme
    )

    $layoutSpec = Resolve-DotfilesTuiLayout `
        -FrameSet $FrameSet `
        -Layout $Layout `
        -Kind 'Progress' `
        -LeftWidth $LeftWidth `
        -LineLimit $LogLimit

    return [pscustomobject]@{
        FrameSet     = $FrameSet
        Title        = $Title
        Total        = $Total
        Index        = 0
        Layout       = $layoutSpec.Name
        LeftWidth    = $layoutSpec.LeftWidth
        RightWidth   = $layoutSpec.RightWidth
        RenderHeight = $layoutSpec.RenderHeight
        LogLimit     = $layoutSpec.LineLimit
        LoopFrames   = Get-DotfilesTuiLoopFrameNames -FrameSet $FrameSet
        LoopIndex    = 0
        PulseIndex   = 0
        HasRendered  = $false
        CurrentId    = ''
        CurrentName  = ''
        CurrentState = 'idle'
        Lines        = New-Object System.Collections.Generic.List[string]
        Results      = New-Object System.Collections.Generic.List[object]
        Theme        = $Theme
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
    Step-DotfilesTuiFramePulse -State $State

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
        $frameStyle = Get-DotfilesTuiFrameLineStyle -State $State -FrameName $FrameName -FrameIndex $frameIndex
        $theme = Get-DotfilesTuiObjectProperty -Object $State -Name 'Theme'
        $dividerStyle = Get-DotfilesTuiObjectProperty -Object $theme -Name 'Divider'
        $rightStyle = Get-DotfilesTuiAmbientRightStyle -State $State -Line $rightText -Row $row

        $left = Format-DotfilesTuiStyledText -Text $left -Style $frameStyle
        $divider = Format-DotfilesTuiStyledText -Text '│' -Style $dividerStyle
        $right = Format-DotfilesTuiStyledText -Text $right -Style $rightStyle

        Write-Host "$left $divider $right"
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
        [ValidateSet('Auto', 'Full', 'Compact')]
        [string] $Layout = 'Auto',

        [Parameter()]
        [int] $LeftWidth = 0,

        [Parameter()]
        [int] $RightLineLimit = 0,

        [Parameter()]
        [AllowNull()]
        [object] $Theme
    )

    $layoutSpec = Resolve-DotfilesTuiLayout `
        -FrameSet $FrameSet `
        -Layout $Layout `
        -Kind 'Ambient' `
        -LeftWidth $LeftWidth `
        -LineLimit $RightLineLimit

    return [pscustomobject]@{
        FrameSet       = $FrameSet
        Title          = $Title
        Layout         = $layoutSpec.Name
        LeftWidth      = $layoutSpec.LeftWidth
        RightWidth     = $layoutSpec.RightWidth
        RenderHeight   = $layoutSpec.RenderHeight
        RightLineLimit = $layoutSpec.LineLimit
        LoopFrames     = Get-DotfilesTuiLoopFrameNames -FrameSet $FrameSet
        LoopIndex      = 0
        PulseIndex     = 0
        HasRendered    = $false
        Theme          = $Theme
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
    Step-DotfilesTuiFramePulse -State $State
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
        $frameStyle = Get-DotfilesTuiFrameLineStyle -State $State -FrameName $FrameName -FrameIndex $frameIndex
        $theme = Get-DotfilesTuiObjectProperty -Object $State -Name 'Theme'
        $dividerStyle = Get-DotfilesTuiObjectProperty -Object $theme -Name 'Divider'
        $rightStyle = Get-DotfilesTuiAmbientRightStyle -State $State -Line $rightText -Row $row

        $left = Format-DotfilesTuiStyledText -Text $left -Style $frameStyle
        $divider = Format-DotfilesTuiStyledText -Text '│' -Style $dividerStyle
        $right = Format-DotfilesTuiStyledText -Text $right -Style $rightStyle

        Write-Host "$left $divider $right"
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
