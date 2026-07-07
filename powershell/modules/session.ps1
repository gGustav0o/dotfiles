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
