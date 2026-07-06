# ----- Session guards -----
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
