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

    if ([bool] (Get-Variable -Name DotfilesSplashShown -Scope Global -ValueOnly -ErrorAction SilentlyContinue)) {
        return $false
    }

    try {
        if ([Console]::BufferWidth -lt 72 -or [Console]::WindowHeight -lt 12) {
            return $false
        }
    }
    catch {
        Write-DotfilesDebug -Component 'splash' -Message $_.Exception.Message
        return $false
    }

    return $true
}

function Get-DotfilesSplashCanvasSize {
    try {
        return [pscustomobject]@{
            Width  = [Console]::WindowWidth
            Height = [Console]::WindowHeight
        }
    }
    catch {
        Write-DotfilesDebug -Component 'splash' -Message $_.Exception.Message
        return $null
    }
}

function New-DotfilesSplashFrame {
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string[]] $Lines,

        [Parameter(Mandatory = $true)]
        [int] $DelayMs,

        [Parameter()]
        [System.ConsoleColor] $ForegroundColor = [System.ConsoleColor]::DarkMagenta
    )

    return [pscustomobject]@{
        Lines           = $Lines
        DelayMs         = $DelayMs
        ForegroundColor = $ForegroundColor
    }
}

function Get-DotfilesTerminalDisplayWidth {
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

function Get-DotfilesSplashFrames {
    return @(
        (New-DotfilesSplashFrame -DelayMs 260 -ForegroundColor DarkGray -Lines @(
            '·────────────────────────·─────────────────────────·'
            ''
            ''
            '                   ╭────────────────╮'
            '                   │     至 尊      │'
            '                   │ G U S T A V O  │'
            '                   ╰────────────────╯'
            ''
            '·────────────────────────·─────────────────────────·'
        )),
        (New-DotfilesSplashFrame -DelayMs 120 -ForegroundColor DarkGray -Lines @(
            '⟡────────────────────────◆─────────────────────────⟡'
            ''
            ''
            '                   ╭────────────────╮'
            '                   │     至 尊      │'
            '                   │ G U S T A V O  │'
            '                   ╰────────────────╯'
            ''
            '⟡────────────────────────◆─────────────────────────⟡'
        )),
        (New-DotfilesSplashFrame -DelayMs 240 -ForegroundColor DarkGray -Lines @(
            '⟡────────────────────────◆─────────────────────────⟡'
            '        ⍲                                      ⍲'
            '       ╱ ╲                                    ╱ ╲'
            '                   ╭────────────────╮'
            '                   │     至 尊      │'
            '                   │ G U S T A V O  │'
            '                   ╰────────────────╯'
            ''
            '⟡────────────────────────◆─────────────────────────⟡'
        )),
        (New-DotfilesSplashFrame -DelayMs 120 -ForegroundColor DarkMagenta -Lines @(
            '⟡────────────────────────◆─────────────────────────⟡'
            '        ⍲                                      ⍲'
            '       ╱ ╲                                    ╱ ╲'
            '    ╱ ╲╲◆╱╱ ╲      ╭────────────────╮      ╱ ╲╲◆╱╱ ╲'
            '                   │     至 尊      │'
            '                   │ G U S T A V O  │'
            '                   ╰────────────────╯'
            ''
            '⟡────────────────────────◆─────────────────────────⟡'
        )),
        (New-DotfilesSplashFrame -DelayMs 240 -ForegroundColor DarkMagenta -Lines @(
            '⟡────────────────────────◆─────────────────────────⟡'
            '        ⍲                                      ⍲'
            '       ╱ ╲                                    ╱ ╲'
            '    ╱ ╲╲◇╱╱ ╲      ╭────────────────╮      ╱ ╲╲◇╱╱ ╲'
            '                   │     至 尊      │'
            '                   │ G U S T A V O  │'
            '                   ╰────────────────╯'
            ''
            '⟡────────────────────────◆─────────────────────────⟡'
        )),
        (New-DotfilesSplashFrame -DelayMs 240 -ForegroundColor DarkMagenta -Lines @(
            '⟡────────────────────────◆─────────────────────────⟡'
            '        ⍲                                      ⍲'
            '       ╱ ╲                                    ╱ ╲'
            '    ╱ ╲╲◆╱╱ ╲      ╭────────────────╮      ╱ ╲╲◆╱╱ ╲'
            '    ╲ ╱╱ ╲╲ ╱      │     至 尊      │      ╲ ╱╱ ╲╲ ╱'
            '                   │ G U S T A V O  │'
            '                   ╰────────────────╯'
            ''
            '⟡────────────────────────◆─────────────────────────⟡'
        )),
        (New-DotfilesSplashFrame -DelayMs 120 -ForegroundColor DarkMagenta -Lines @(
            '⟡────────────────────────◆─────────────────────────⟡'
            '        ⍲                                      ⍲'
            '       ╱ ╲                                    ╱ ╲'
            '    ╱ ╲╲◆╱╱ ╲      ╭────────────────╮      ╱ ╲╲◆╱╱ ╲'
            '    ╲ ╱╱ ╲╲ ╱      │     至 尊      │      ╲ ╱╱ ╲╲ ╱'
            '       ╲ ╱         │ G U S T A V O  │         ╲ ╱'
            '                   ╰────────────────╯'
            ''
            '⟡────────────────────────◆─────────────────────────⟡'
        )),
        (New-DotfilesSplashFrame -DelayMs 240 -ForegroundColor Magenta -Lines @(
            '⟡────────────────────────◆─────────────────────────⟡'
            '        ⍲                                      ⍲'
            '       ╱ ╲                                    ╱ ╲'
            '    ╱ ╲╲◆╱╱ ╲      ╭────────────────╮      ╱ ╲╲◆╱╱ ╲'
            '    ╲ ╱╱ ╲╲ ╱      │  ── 至 尊 ──   │      ╲ ╱╱ ╲╲ ╱'
            '       ╲ ╱         │ G U S T A V O  │         ╲ ╱'
            '        ⍱          ╰────────────────╯          ⍱'
            ''
            '⟡────────────────────────◆─────────────────────────⟡'
        )),
        (New-DotfilesSplashFrame -DelayMs 120 -ForegroundColor DarkMagenta -Lines @(
            '⟡────────────────────◆──◆──◆───────────────────────⟡'
            '        ⍲                                      ⍲'
            '       ╱ ╲                                    ╱ ╲'
            '    ╱ ╲╲◆╱╱ ╲      ╭────────────────╮      ╱ ╲╲◆╱╱ ╲'
            '    ╲ ╱╱ ╲╲ ╱      │  ── 至 尊 ──   │      ╲ ╱╱ ╲╲ ╱'
            '       ╲ ╱         │ G U S T A V O  │         ╲ ╱'
            '        ⍱          ╰────────────────╯          ⍱'
            ''
            '⟡────────────────────◆──◆──◆───────────────────────⟡'
        )),
        (New-DotfilesSplashFrame -DelayMs 240 -ForegroundColor DarkMagenta -Lines @(
            '⟡─────────────────◆──────◆──────◆──────────────────⟡'
            '        ⍲                                      ⍲'
            '       ╱ ╲                                    ╱ ╲'
            '    ╱ ╲╲◆╱╱ ╲      ╭────────────────╮      ╱ ╲╲◆╱╱ ╲'
            '    ╲ ╱╱ ╲╲ ╱      │  ── 至 尊 ──   │      ╲ ╱╱ ╲╲ ╱'
            '       ╲ ╱         │ G U S T A V O  │         ╲ ╱'
            '        ⍱          ╰────────────────╯          ⍱'
            ''
            '⟡─────────────────◆──────◆──────◆──────────────────⟡'
        )),
        (New-DotfilesSplashFrame -DelayMs 260 -ForegroundColor Magenta -Lines @(
            '⟡─────────────────◆──────◆──────◆──────────────────⟡'
            '        ⍲                                      ⍲'
            '       ╱ ╲                                    ╱ ╲'
            '    ╱ ╲╲◆╱╱ ╲      ╭────────────────╮      ╱ ╲╲◆╱╱ ╲'
            '    ╲ ╱╱ ╲╲ ╱      │  ── 至 尊 ──   │      ╲ ╱╱ ╲╲ ╱'
            '       ╲ ╱         │ G U S T A V O  │         ╲ ╱'
            '        ⍱          ╰────────────────╯          ⍱'
            ''
            '⟡─────────────────◆──────◆──────◆──────────────────⟡'
        )),
        (New-DotfilesSplashFrame -DelayMs 260 -ForegroundColor DarkMagenta -Lines @(
            '⟡────────────────────────◆─────────────────────────⟡'
            '        ⍲                                      ⍲'
            '       ╱ ╲                                    ╱ ╲'
            '    ╱ ╲╲◆╱╱ ╲      ╭────────────────╮      ╱ ╲╲◆╱╱ ╲'
            '    ╲ ╱╱ ╲╲ ╱      │  ── 至 尊 ──   │      ╲ ╱╱ ╲╲ ╱'
            '       ╲ ╱         │ G U S T A V O  │         ╲ ╱'
            '        ⍱          ╰────────────────╯          ⍱'
            ''
            '⟡────────────────────────◆─────────────────────────⟡'
        )),
        (New-DotfilesSplashFrame -DelayMs 280 -ForegroundColor DarkMagenta -Lines @(
            '⟡────────────────────────◆─────────────────────────⟡'
            '        ⍲                                      ⍲'
            '       ╱ ╲                                    ╱ ╲'
            '    ╱ ╲╲◆╱╱ ╲      ╭────────────────╮      ╱ ╲╲◆╱╱ ╲'
            '    ╲ ╱╱ ╲╲ ╱      │     至 尊      │      ╲ ╱╱ ╲╲ ╱'
            '       ╲ ╱         │ G U S T A V O  │         ╲ ╱'
            '        ⍱          ╰────────────────╯          ⍱'
            ''
            '⟡────────────────────────◆─────────────────────────⟡'
        )),
        (New-DotfilesSplashFrame -DelayMs 740 -ForegroundColor DarkMagenta -Lines @(
            '⟡────────────────────────◆─────────────────────────⟡'
            '        ⍲                                      ⍲'
            '       ╱ ╲                                    ╱ ╲'
            '    ╱ ╲╲◆╱╱ ╲      ╭────────────────╮      ╱ ╲╲◆╱╱ ╲'
            '    ╲ ╱╱ ╲╲ ╱      │     至 尊      │      ╲ ╱╱ ╲╲ ╱'
            '       ╲ ╱         │ G U S T A V O  │         ╲ ╱'
            '        ⍱          ╰────────────────╯          ⍱'
            ''
            '⟡────────────────────────◆─────────────────────────⟡'
        ))
    )
}

function Write-DotfilesSplashFrame {
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string[]] $Lines,

        [Parameter(Mandatory = $true)]
        [int] $Width,

        [Parameter(Mandatory = $true)]
        [int] $Height,

        [Parameter(Mandatory = $true)]
        [char] $Escape,

        [Parameter()]
        [System.ConsoleColor] $ForegroundColor = [System.ConsoleColor]::DarkMagenta
    )

    $contentWidth = 0

    foreach ($line in $Lines) {
        $contentWidth = [Math]::Max($contentWidth, (Get-DotfilesTerminalDisplayWidth -Text $line))
    }
    $leftPadding = [Math]::Max(0, [Math]::Floor(($Width - $contentWidth) / 2))
    $topPadding = [Math]::Max(0, [Math]::Floor(($Height - $Lines.Count - 1) / 2))
    $prefix = ' ' * $leftPadding

    Write-Host -NoNewline ('{0}[2J{0}[H' -f $Escape)

    for ($index = 0; $index -lt $topPadding; $index++) {
        Write-Host ''
    }

    foreach ($line in $Lines) {
        Write-Host "$prefix$line" -ForegroundColor $ForegroundColor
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

    $splashFrames = Get-DotfilesSplashFrames
    $escape = [char] 27

    try {
        Write-Host -NoNewline ('{0}[?25l' -f $escape)

        foreach ($frame in $splashFrames) {
            Write-DotfilesSplashFrame `
                -Lines $frame.Lines `
                -Width $canvasSize.Width `
                -Height $canvasSize.Height `
                -Escape $escape `
                -ForegroundColor $frame.ForegroundColor

            Start-Sleep -Milliseconds $frame.DelayMs
        }
    }
    finally {
        Write-Host -NoNewline ('{0}[?25h' -f $escape)
    }
}

Invoke-DotfilesOptional -Component 'splash' -Script {
    Show-DotfilesSplash
}
