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
        Write-DotfilesDebug -Component 'dragon-pet' -Message $_.Exception.Message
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
        Write-DotfilesDebug -Component 'dragon-pet' -Message $_.Exception.Message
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
        Write-DotfilesDebug -Component 'dragon-pet' -Message $_.Exception.Message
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
        Write-DotfilesDebug -Component 'dragon-pet' -Message $_.Exception.Message
    }
}

function Test-DragonPetPromptWrapper {
    param(
        [AllowNull()]
        [scriptblock] $ScriptBlock
    )

    return $null -ne $ScriptBlock -and $ScriptBlock.ToString() -match '\bInvoke-DragonPetPrompt\b'
}

function Invoke-DragonPetPrompt {
    $dragonPetLastSuccess = $?
    $dragonPetLastExitCode = $LASTEXITCODE

    try {
        Invoke-DragonPetPromptHook -LastSuccess $dragonPetLastSuccess -LastExitCode $dragonPetLastExitCode
    }
    catch {
        Write-DotfilesDebug -Component 'dragon-pet' -Message $_.Exception.Message
    }

    if ($null -ne $script:DragonPetPromptDelegate) {
        try {
            & $script:DragonPetPromptDelegate
            return
        }
        catch {
            Write-DotfilesDebug -Component 'dragon-pet' -Message "Prompt delegate failed: $($_.Exception.Message)"
        }
    }

    "PS $($executionContext.SessionState.Path.CurrentLocation)> "
}

function Set-DragonPetPromptWrapper {
    $currentPromptCommand = Get-Command prompt -ErrorAction SilentlyContinue
    $currentPrompt = if ($null -eq $currentPromptCommand) {
        $null
    }
    else {
        $currentPromptCommand.ScriptBlock
    }

    if (-not (Test-DragonPetPromptWrapper -ScriptBlock $currentPrompt)) {
        $script:DragonPetPromptDelegate = $currentPrompt
    }

    function global:prompt {
        Invoke-DragonPetPrompt
    }
}

Invoke-DotfilesOptional -Component 'dragon-pet' -Script {
    Set-DragonPetPromptWrapper
}

# <<< dragon-pet-wezterm <<<
