# ----- Startup splash -----
function Test-DotfilesSplashEnabled {
    if (-not (Test-DotfilesInteractiveSession)) {
        return $false
    }

    if ($env:DOTFILES_NO_SPLASH -eq '1') {
        return $false
    }

    if ($env:CI -eq 'true' -or $env:TF_BUILD -eq 'True' -or $env:GITHUB_ACTIONS -eq 'true') {
        return $false
    }

    if ($global:DotfilesSplashShown) {
        return $false
    }

    try {
        if ([Console]::BufferWidth -lt 72 -or [Console]::WindowHeight -lt 12) {
            return $false
        }
    }
    catch {
        return $false
    }

    return $true
}

function Get-DotfilesSplashCanvasSize {
    try {
        return [pscustomobject]@{
            Width  = [Console]::BufferWidth
            Height = [Console]::WindowHeight
        }
    }
    catch {
        return $null
    }
}

function Get-DotfilesSplashTitleLines {
    return @(
        '╭────────────────────────────────────────────╮'
        '│                                            │'
        '│                  至 尊                     │'
        '│              G U S T A V O                 │'
        '│                                            │'
        '╰────────────────────────────────────────────╯'
    )
}

function Get-DotfilesThronePulseFrames {
    return @(
        @(
            '       '
            '   ╷   '
            '   ╵   '
            '       '
            '       '
            '       '
        ),
        @(
            '       '
            '   ╷   '
            '  ─◆─  '
            '   ╵   '
            '       '
            '       '
        ),
        @(
            '       '
            '  ╱╷╲  '
            '  ─◆─  '
            '  ╲╵╱  '
            '       '
            '       '
        ),
        @(
            '       '
            '  ╱╷╲  '
            '  ═◆═  '
            '  ╲╵╱  '
            '   │   '
            '       '
        ),
        @(
            '       '
            '  ╱╷╲  '
            '  ─◆─  '
            '  ╲╵╱  '
            '   │   '
            '       '
        )
    )
}

function Join-DotfilesSplashFrame {
    param(
        [Parameter(Mandatory = $true)]
        [string[]] $TitleLines,

        [Parameter(Mandatory = $true)]
        [string[]] $PulseLines
    )

    $lines = New-Object System.Collections.Generic.List[string]

    for ($index = 0; $index -lt $TitleLines.Count; $index++) {
        $lines.Add("$($TitleLines[$index])  $($PulseLines[$index])")
    }

    return $lines
}

function Write-DotfilesSplashFrame {
    param(
        [Parameter(Mandatory = $true)]
        [string[]] $Lines,

        [Parameter(Mandatory = $true)]
        [int] $Width,

        [Parameter(Mandatory = $true)]
        [int] $Height,

        [Parameter(Mandatory = $true)]
        [char] $Escape
    )

    $contentWidth = ($Lines | Measure-Object -Property Length -Maximum).Maximum
    $leftPadding = [Math]::Max(0, [Math]::Floor(($Width - $contentWidth) / 2))
    $topPadding = [Math]::Max(0, [Math]::Floor(($Height - $Lines.Count - 1) / 2))
    $prefix = ' ' * $leftPadding

    Write-Host -NoNewline ('{0}[2J{0}[H' -f $Escape)

    for ($index = 0; $index -lt $topPadding; $index++) {
        Write-Host ''
    }

    foreach ($line in $Lines) {
        Write-Host "$prefix$line" -ForegroundColor DarkMagenta
    }

    Write-Host -NoNewline ('{0}[{1};1H' -f $Escape, $Height)
}

function Show-DotfilesSplash {
    if (-not (Test-DotfilesSplashEnabled)) {
        return
    }

    $global:DotfilesSplashShown = $true

    $canvasSize = Get-DotfilesSplashCanvasSize

    if ($null -eq $canvasSize) {
        return
    }

    $titleLines = Get-DotfilesSplashTitleLines
    $pulseFrames = Get-DotfilesThronePulseFrames
    $escape = [char] 27

    try {
        Write-Host -NoNewline ('{0}[?25l' -f $escape)

        foreach ($pulseFrame in $pulseFrames) {
            Write-DotfilesSplashFrame `
                -Lines (Join-DotfilesSplashFrame -TitleLines $titleLines -PulseLines $pulseFrame) `
                -Width $canvasSize.Width `
                -Height $canvasSize.Height `
                -Escape $escape

            Start-Sleep -Milliseconds 90
        }
    }
    finally {
        Write-Host -NoNewline ('{0}[?25h' -f $escape)
    }
}

Show-DotfilesSplash
