# ==============================
# PowerShell profile
# ==============================

# ----- PSReadLine -----
if (Get-Module -ListAvailable -Name PSReadLine) {
    Import-Module PSReadLine

    Set-PSReadLineOption -EditMode Windows
    Set-PSReadLineOption -PredictionSource History
    Set-PSReadLineOption -PredictionViewStyle ListView

    Set-PSReadLineKeyHandler -Key Tab -Function MenuComplete
    Set-PSReadLineKeyHandler -Key Ctrl+d -Function DeleteCharOrExit
    Set-PSReadLineKeyHandler -Key Ctrl+Backspace -Function BackwardKillWord
}

# ----- File and folder icons -----
if (Get-Module -ListAvailable -Name Terminal-Icons) {
    Import-Module Terminal-Icons
}

# ----- Convenience functions -----

function c {
    Clear-Host
}

function reload-profile {
    . $PROFILE
}

function edit-profile {
    nano $PROFILE
}

function edit-wezterm {
    nano "$HOME\.wezterm.lua"
}

# ----- Unix-like ls via eza -----
if (Get-Command eza -ErrorAction SilentlyContinue) {
    Remove-Item Alias:ls -ErrorAction SilentlyContinue -Force

    function global:ls {
        eza --icons=auto --group-directories-first @args
    }

    function global:ll {
        eza -l --icons=auto --group-directories-first @args
    }

    function global:la {
        eza -la --icons=auto --group-directories-first @args
    }

    function global:lt {
        eza --tree --level=2 --icons=auto --group-directories-first @args
    }
}
else {
    function global:ll {
        Get-ChildItem @args
    }

    function global:la {
        Get-ChildItem -Force @args
    }
}

function mkcd {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    New-Item -ItemType Directory -Path $Path -Force | Out-Null
    Set-Location $Path
}

function touch {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    if (Test-Path $Path) {
        (Get-Item $Path).LastWriteTime = Get-Date
    }
    else {
        New-Item -ItemType File -Path $Path | Out-Null
    }
}

function which {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name
    )

    Get-Command $Name | Select-Object Name, CommandType, Source, Version
}

function grep {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Pattern,

        [string] $Path = "."
    )

    if (Get-Command rg -ErrorAction SilentlyContinue) {
        rg --hidden --glob '!.git' --line-number --column --smart-case $Pattern $Path
    }
    else {
        Select-String -Path $Path -Pattern $Pattern
    }
}

# ----- Oh My Posh -----
oh-my-posh init pwsh --config "$HOME\.config\oh-my-posh\obsidian-violet-compact.omp.json" | Invoke-Expression

# >>> dragon-pet-wezterm >>>
# Sends lightweight shell/context events to WezTerm via OSC 1337 SetUserVar.
# Keep this block at the end of $PROFILE, after oh-my-posh initialization.

function Send-DragonPetWezTermVar {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [string] $Value
    )

    try {
        $esc = [char]27
        $bel = [char]7
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($Value)
        $encoded = [Convert]::ToBase64String($bytes)
        [Console]::Out.Write($esc + "]1337;SetUserVar=" + $Name + "=" + $encoded + $bel)
    }
    catch {
    }
}

function New-DragonPetPayload {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Event
    )

    $script:DragonPetSeq = [int]($script:DragonPetSeq + 1)
    return "$Event|$script:DragonPetSeq|$(Get-Date -Format o)"
}

function Test-DragonPetGitRepo {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    try {
        $item = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue

        if ($null -eq $item) {
            return $false
        }

        if (-not $item.PSIsContainer) {
            $item = $item.Directory
        }

        while ($null -ne $item) {
            if (Test-Path -LiteralPath (Join-Path $item.FullName '.git')) {
                return $true
            }

            $item = $item.Parent
        }
    }
    catch {
    }

    return $false
}

function Get-DragonPetContext {
    try {
        $location = Get-Location
        $path = $location.ProviderPath

        if ([string]::IsNullOrWhiteSpace($path)) {
            return 'default'
        }

        $normalized = $path.ToLowerInvariant()

        if ($normalized -match '[\\/]\.git($|[\\/])') {
            return 'git_internals'
        }

        if ($normalized -match '[\\/](build|cmake-build-[^\\/]+)($|[\\/])') {
            return 'build'
        }

        if ($normalized -match '[\\/](test|tests|gtest|googletest)($|[\\/])') {
            return 'test'
        }

        if ($normalized -match '[\\/](media|pictures|images|terminal-themes)($|[\\/])') {
            return 'media'
        }

        if (Test-DragonPetGitRepo -Path $path) {
            return 'git'
        }
    }
    catch {
    }

    return 'default'
}

function Get-DragonPetCommandEvent {
    param(
        [string] $CommandLine,
        [bool] $Succeeded,
        [int] $DurationMs
    )

    if ($null -eq $CommandLine) {
        return $null
    }

    $cmd = $CommandLine.Trim()

    if ([string]::IsNullOrWhiteSpace($cmd)) {
        return $null
    }

    $lower = $cmd.ToLowerInvariant()

    $isTest = $lower -match '\b(ctest|gtest|pytest|npm\s+test|dotnet\s+test)\b'
    $isBuild = $lower -match '\b(cmake|ninja|msbuild|make|cargo\s+build|dotnet\s+build)\b'
    $isGit = $lower -match '(^|\s)git(\s|$)'
    $isCodex = $lower -match '\b(codex|claude|aider)\b'
    $isEditor = $lower -match '(^|\s)(nano|vim|nvim|code)(\s|$)'

    if (-not $Succeeded) {
        if ($isTest) {
            return 'test_failed'
        }

        if ($isBuild) {
            return 'build_failed'
        }

        return 'failed'
    }

    if ($DurationMs -ge 10000) {
        return 'long'
    }

    if ($isCodex) {
        return 'summon'
    }

    if ($isEditor) {
        return 'scroll'
    }

    if ($isTest) {
        return 'test_success'
    }

    if ($isBuild) {
        return 'build_success'
    }

    if ($isGit) {
        if ($lower -match '\b(commit|merge|rebase|push|pull|fetch|checkout|switch|stash|reset)\b') {
            return 'git_action'
        }

        return 'git'
    }

    return 'success'
}

function Invoke-DragonPetPromptHook {
    param(
        [bool] $LastSuccess,
        [object] $LastExitCode
    )

    try {
        $history = Get-History -Count 1 -ErrorAction SilentlyContinue

        if ($null -ne $history -and $history.Id -ne $script:DragonPetLastHistoryId) {
            $script:DragonPetLastHistoryId = $history.Id

            $durationMs = 0

            if ($null -ne $history.StartExecutionTime -and $null -ne $history.EndExecutionTime) {
                $duration = $history.EndExecutionTime - $history.StartExecutionTime
                $durationMs = [int]$duration.TotalMilliseconds
            }

            $event = Get-DragonPetCommandEvent `
                -CommandLine $history.CommandLine `
                -Succeeded $LastSuccess `
                -DurationMs $durationMs

            if (-not [string]::IsNullOrWhiteSpace($event)) {
                Send-DragonPetWezTermVar -Name 'dragon_event' -Value (New-DragonPetPayload -Event $event)
            }
        }

        $context = Get-DragonPetContext

        if ($context -ne $script:DragonPetLastContext) {
            $script:DragonPetLastContext = $context
            Send-DragonPetWezTermVar -Name 'dragon_context' -Value (New-DragonPetPayload -Event $context)
        }
    }
    catch {
    }
}

if (-not $script:DragonPetPromptWrapped) {
    $script:DragonPetOriginalPrompt = (Get-Command prompt -ErrorAction SilentlyContinue).ScriptBlock
    $script:DragonPetPromptWrapped = $true
}

function global:prompt {
    $dragonPetLastSuccess = $?
    $dragonPetLastExitCode = $LASTEXITCODE

    try {
        Invoke-DragonPetPromptHook -LastSuccess $dragonPetLastSuccess -LastExitCode $dragonPetLastExitCode
    }
    catch {
    }

    if ($null -ne $script:DragonPetOriginalPrompt) {
        & $script:DragonPetOriginalPrompt
    }
    else {
        "PS $($executionContext.SessionState.Path.CurrentLocation)> "
    }
}

# <<< dragon-pet-wezterm <<<
# ----- WezTerm dragon pet control -----

$global:DragonPetEnabled = $true

function Set-WezTermUserVar {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [string] $Value
    )

    $esc = [char]27
    $encoded = [Convert]::ToBase64String(
        [System.Text.Encoding]::UTF8.GetBytes($Value)
    )

    [Console]::Write("$esc]1337;SetUserVar=$Name=$encoded`a")
}

function pet {
    param(
        [Parameter(Position = 0)]
        [ValidateSet('on', 'off', 'toggle', 'status')]
        [string] $Command = 'status'
    )

    switch ($Command) {
        'on' {
            $global:DragonPetEnabled = $true
            Set-WezTermUserVar -Name 'dragon_pet_enabled' -Value 'on'
            Write-Host 'dragon pet: on'
        }

        'off' {
            $global:DragonPetEnabled = $false
            Set-WezTermUserVar -Name 'dragon_pet_enabled' -Value 'off'
            Write-Host 'dragon pet: off'
        }

        'toggle' {
            if ($global:DragonPetEnabled) {
                pet off
            }
            else {
                pet on
            }
        }

        'status' {
            if ($global:DragonPetEnabled) {
                Write-Host 'dragon pet: on'
            }
            else {
                Write-Host 'dragon pet: off'
            }
        }
    }
}

function pet-on {
    pet on
}

function pet-off {
    pet off
}

function pet-toggle {
    pet toggle
}
