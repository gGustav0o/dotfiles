<#
.SYNOPSIS
Runs an ambient terminal ritual animation until cancelled.

.DESCRIPTION
Renders the Dread Sigil loop with a dramatic right-side status/code feed.
The script is intended to run as a foreground terminal UI and exits cleanly on
Ctrl+C. WezTerm integration can observe dotfiles_ritual_active through OSC 1337
SetUserVar.

.PARAMETER TickMs
Delay between frames in milliseconds. Defaults to 130.

.PARAMETER Force
Run even when the terminal capability check fails.

.PARAMETER FrameLimit
Optional number of frames to render before exiting. Defaults to 0, which runs
until cancelled.

.EXAMPLE
pwsh -NoLogo -NoProfile -File scripts\ritual.ps1
#>
[CmdletBinding()]
param(
    [Parameter()]
    [ValidateRange(25, 2000)]
    [int] $TickMs = 130,

    [Parameter()]
    [switch] $Force,

    [Parameter()]
    [ValidateRange(0, 100000)]
    [int] $FrameLimit = 0
)

Set-StrictMode -Version Latest

$scriptRoot = $PSScriptRoot
$repoRoot = Split-Path -Parent $scriptRoot
$tuiLibrary = Join-Path $scriptRoot 'lib\tui.ps1'
$frameAsset = Join-Path $repoRoot 'ascii-arts\Dread-Sigil-frames.txt'

. $tuiLibrary

function Set-DotfilesRitualWezTermState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('on', 'off')]
        [string] $State
    )

    try {
        if ([Console]::IsOutputRedirected) {
            return
        }

        $escape = [char] 27
        $bel = [char] 7
        $encoded = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($State))
        [Console]::Out.Write($escape + "]1337;SetUserVar=dotfiles_ritual_active=$encoded" + $bel)
    }
    catch {
        # The ritual should remain usable outside WezTerm.
    }
}

function Get-DotfilesRitualLines {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [int] $Tick
    )

    $phase = $Tick % 8
    $pulse = @('idle', 'wake', 'bind', 'seal', 'flare', 'crown', 'veil', 'return')[$phase]
    $spinner = @('|', '/', '-', '\')[$Tick % 4]
    $clock = Get-Date -Format 'HH:mm:ss'
    $nonce = '{0:X4}' -f (($Tick * 1103 + 4919) % 65536)
    $load = (($Tick * 7) % 100)
    $gate = if (($Tick % 12) -lt 6) { 'OPEN' } else { 'SEALED' }
    $code = @(
        'sigil.bind("obsidian.crown")'
        'rite.channel = "bootstrap:void"'
        'seal.rotate(clockwise = true)'
        'glyphs.attune(mode = "sovereign")'
        'watcher.pulse(interval = slow)'
        'terminal.vow = "noiseless-fire"'
        'vault.trace(level = ceremonial)'
        'circuit.invoke("dread-sigil")'
    )
    $start = $Tick % $code.Count

    return @(
        "RITUAL STATUS       $spinner $pulse"
        "CHRONO LOCK         $clock"
        "OBSIDIAN NONCE      0x$nonce"
        "GATE STATE          $gate"
        "SIGNAL LOAD         $load%"
        ''
        ':: ceremonial trace'
        ('> ' + $code[$start])
        ('> ' + $code[($start + 1) % $code.Count])
        ('> ' + $code[($start + 2) % $code.Count])
        ('> ' + $code[($start + 3) % $code.Count])
        ''
        ':: oath'
        'while ($sigil.IsAwake) {'
        '    $crown.BurnWithoutSmoke()'
        '    $terminal.KeepTheGate()'
        '}'
    )
}

function New-DotfilesRitualTheme {
    [CmdletBinding()]
    param()

    $muted = New-DotfilesTuiTextStyle -Foreground '#6b6078' -Dim
    $right = New-DotfilesTuiTextStyle -Foreground '#c9c2d3'
    $accent = New-DotfilesTuiTextStyle -Foreground '#c77dff'
    $bright = New-DotfilesTuiTextStyle -Foreground '#dda0ff' -Bold
    $cyan = New-DotfilesTuiTextStyle -Foreground '#73f4e2'
    $seal = New-DotfilesTuiTextStyle -Foreground '#8fbcff'
    $ember = New-DotfilesTuiTextStyle -Foreground '#ff9f43'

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

            if ($Line.StartsWith('>')) {
                return $Theme.Cyan
            }

            if ($Line -match '^\s') {
                return $Theme.Muted
            }

            if ($Line -match '\b(OPEN|SEALED)\b') {
                return $Theme.Seal
            }

            if ($Line -match '\b(flare|crown|BurnWithoutSmoke|noiseless-fire)\b') {
                return $Theme.Ember
            }

            return $Theme.Right
        }
    }
}

if (-not $Force -and -not (Test-DotfilesTuiSupported -MinimumWidth 90 -MinimumHeight 24)) {
    Write-Warning 'Ritual TUI is not available in this terminal. Run in an interactive terminal with at least 90x24 cells, or pass -Force.'
    exit 1
}

$frameSet = Read-DotfilesTuiFrameSet -Path $frameAsset
$state = New-DotfilesTuiAmbientState `
    -FrameSet $frameSet `
    -Title 'DREAD SIGIL RITUAL' `
    -RightLineLimit 18 `
    -Theme (New-DotfilesRitualTheme)
$escapeChar = [char] 27
$tick = 0

try {
    Set-DotfilesRitualWezTermState -State 'on'
    Write-Host -NoNewline ('{0}[?25l' -f $escapeChar)

    while ($FrameLimit -le 0 -or $tick -lt $FrameLimit) {
        Render-DotfilesTuiAmbient -State $state -RightLines (Get-DotfilesRitualLines -Tick $tick)
        $tick++
        Start-Sleep -Milliseconds $TickMs
    }
}
finally {
    Set-DotfilesRitualWezTermState -State 'off'
    Write-Host -NoNewline ('{0}[?25h{0}[0m{0}[2J{0}[H' -f $escapeChar)
}
