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
        Set-DotfilesWezTermUserVar -Name $Name -Value $Value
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

function Test-DragonPetCommandUsesNativeExitCode {
    param(
        [AllowNull()]
        [string] $CommandLine
    )

    if ([string]::IsNullOrWhiteSpace($CommandLine)) {
        return $false
    }

    $lower = $CommandLine.Trim().ToLowerInvariant()

    return $lower -match '(^|\s)(ctest|gtest|pytest|npm|dotnet|cmake|ninja|msbuild|make|cargo|git|codex|claude|aider|nano|vim|nvim|code)(\.exe)?(\s|$)'
}

function Get-DragonPetHistoryCommandSucceeded {
    param(
        [AllowNull()]
        [object] $History,

        [AllowNull()]
        [object] $LastSuccess,

        [AllowNull()]
        [object] $LastExitCode
    )

    if ($LastSuccess -is [bool]) {
        return $LastSuccess
    }

    if ($null -eq $History) {
        return $null
    }

    $executionStatus = if ($null -eq $History.PSObject.Properties['ExecutionStatus']) {
        ''
    }
    else {
        [string] $History.ExecutionStatus
    }

    switch ($executionStatus) {
        'Failed' {
            return $false
        }

        'Stopped' {
            return $false
        }

        'Completed' {
            if (
                $LastExitCode -is [int] -and
                $LastExitCode -ne 0 -and
                (Test-DragonPetCommandUsesNativeExitCode -CommandLine $History.CommandLine)
            ) {
                return $false
            }

            return $true
        }

        default {
            return $null
        }
    }
}

function Get-DragonPetHistoryDurationMs {
    param(
        [AllowNull()]
        [object] $History
    )

    if ($null -eq $History) {
        return 0
    }

    if (
        $null -ne $History.PSObject.Properties['Duration'] -and
        $History.Duration -is [timespan]
    ) {
        return [int] $History.Duration.TotalMilliseconds
    }

    if ($null -ne $History.StartExecutionTime -and $null -ne $History.EndExecutionTime) {
        $duration = $History.EndExecutionTime - $History.StartExecutionTime
        return [int] $duration.TotalMilliseconds
    }

    return 0
}

function New-DragonPetPromptSnapshot {
    param(
        [AllowNull()]
        [object] $LastSuccess,

        [object] $LastExitCode
    )

    $history = Get-History -Count 1 -ErrorAction SilentlyContinue
    $commandSucceeded = Get-DragonPetHistoryCommandSucceeded -History $history -LastSuccess $LastSuccess -LastExitCode $LastExitCode
    $durationMs = Get-DragonPetHistoryDurationMs -History $history

    return [pscustomobject]@{
        HistoryId        = if ($null -eq $history) { $null } else { $history.Id }
        CommandLine      = if ($null -eq $history) { $null } else { $history.CommandLine }
        CommandSucceeded = $commandSucceeded
        DurationMs       = $durationMs
        LastExitCode     = $LastExitCode
        Context          = Get-DragonPetContext
    }
}

function New-DragonPetPromptState {
    param(
        [AllowNull()]
        [object] $LastHistoryId,

        [AllowNull()]
        [string] $LastContext
    )

    return [pscustomobject]@{
        LastHistoryId = $LastHistoryId
        LastContext   = $LastContext
    }
}

function New-DragonPetPromptEvent {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [string] $Event
    )

    return [pscustomobject]@{
        Name  = $Name
        Event = $Event
    }
}

function Get-DragonPetPromptTransition {
    param(
        [Parameter(Mandatory = $true)]
        [object] $Snapshot,

        [Parameter(Mandatory = $true)]
        [object] $State
    )

    $events = New-Object System.Collections.Generic.List[object]
    $nextHistoryId = $State.LastHistoryId
    $nextContext = $State.LastContext

    if ($null -ne $Snapshot.HistoryId -and $Snapshot.HistoryId -ne $State.LastHistoryId) {
        $nextHistoryId = $Snapshot.HistoryId

        if ($null -ne $Snapshot.CommandSucceeded) {
            $event = Get-DragonPetCommandEvent `
                -CommandLine $Snapshot.CommandLine `
                -Succeeded ([bool] $Snapshot.CommandSucceeded) `
                -DurationMs $Snapshot.DurationMs

            if (-not [string]::IsNullOrWhiteSpace($event)) {
                $events.Add((New-DragonPetPromptEvent -Name 'dragon_event' -Event $event))
            }
        }
    }

    if ($Snapshot.Context -ne $State.LastContext) {
        $nextContext = $Snapshot.Context
        $events.Add((New-DragonPetPromptEvent -Name 'dragon_context' -Event $Snapshot.Context))
    }

    return [pscustomobject]@{
        Events = @($events.ToArray())
        State  = New-DragonPetPromptState -LastHistoryId $nextHistoryId -LastContext $nextContext
    }
}

function Publish-DragonPetPromptEvents {
    param(
        [Parameter()]
        [object[]] $Events = @()
    )

    foreach ($event in @($Events)) {
        Send-DragonPetWezTermVar -Name $event.Name -Value (New-DragonPetPayload -Event $event.Event)
    }
}

function Invoke-DragonPetPromptHook {
    param(
        [AllowNull()]
        [object] $LastSuccess,

        [object] $LastExitCode
    )

    try {
        $snapshot = New-DragonPetPromptSnapshot -LastSuccess $LastSuccess -LastExitCode $LastExitCode
        $state = New-DragonPetPromptState -LastHistoryId $script:DragonPetLastHistoryId -LastContext $script:DragonPetLastContext
        $transition = Get-DragonPetPromptTransition -Snapshot $snapshot -State $state

        $script:DragonPetLastHistoryId = $transition.State.LastHistoryId
        $script:DragonPetLastContext = $transition.State.LastContext

        Publish-DragonPetPromptEvents -Events $transition.Events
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
    # Capture status in the condition so the prompt delegate still observes the
    # previous command's original $? and $LASTEXITCODE.
    if ((($dragonPetLastSuccess = $?) -or $true) -and (($dragonPetLastExitCode = $LASTEXITCODE) -or $true)) {
        if ($null -ne $script:DragonPetPromptDelegate) {
            try {
                $dragonPetPromptOutput = & $script:DragonPetPromptDelegate
            }
            catch {
                Write-DotfilesDebug -Component 'dragon-pet' -Message "Prompt delegate failed: $($_.Exception.Message)"
                $dragonPetPromptOutput = "PS $($executionContext.SessionState.Path.CurrentLocation)> "
            }
        }
        else {
            $dragonPetPromptOutput = "PS $($executionContext.SessionState.Path.CurrentLocation)> "
        }
    }

    Invoke-DragonPetPromptHook -LastSuccess $dragonPetLastSuccess -LastExitCode $dragonPetLastExitCode

    return $dragonPetPromptOutput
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
