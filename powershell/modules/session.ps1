# ----- Session guards and diagnostics -----
function Test-DotfilesDebugEnabled {
    return $env:DOTFILES_DEBUG -eq '1'
}

function Write-DotfilesDebug {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Component,

        [Parameter(Mandatory = $true)]
        [string] $Message
    )

    if (Test-DotfilesDebugEnabled) {
        Write-Warning "dotfiles[$Component]: $Message"
    }
}

function Invoke-DotfilesOptional {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Component,

        [Parameter(Mandatory = $true)]
        [scriptblock] $Script
    )

    try {
        & $Script
    }
    catch {
        Write-DotfilesDebug -Component $Component -Message $_.Exception.Message
    }
}

function Test-DotfilesInteractiveSession {
    if (-not [Environment]::UserInteractive) {
        return $false
    }

    try {
        if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected) {
            return $false
        }
    }
    catch {
        Write-DotfilesDebug -Component 'session' -Message $_.Exception.Message
        return $false
    }

    return $true
}

function Test-DotfilesCommandAvailable {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name
    )

    return $null -ne (Get-Command $Name -ErrorAction SilentlyContinue)
}

function Test-DotfilesWezTermSession {
    if (-not (Test-DotfilesInteractiveSession)) {
        return $false
    }

    return -not [string]::IsNullOrWhiteSpace($env:WEZTERM_PANE)
}

function Set-DotfilesWezTermUserVar {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string] $Value
    )

    try {
        if ([Console]::IsOutputRedirected) {
            return
        }

        $escape = [char]27
        $bel = [char]7
        $encoded = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($Value))
        [Console]::Out.Write($escape + "]1337;SetUserVar=" + $Name + "=" + $encoded + $bel)
    }
    catch {
        Write-DotfilesDebug -Component 'wezterm-user-var' -Message $_.Exception.Message
    }
}
