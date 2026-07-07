# ----- Convenience functions -----

function c {
    Clear-Host
}

function reload-profile {
    . $PROFILE
}

function Get-DotfilesEditorCommand {
    $candidates = @(
        $env:EDITOR
        $env:VISUAL
        'nano'
        'notepad'
    )

    foreach ($candidate in $candidates) {
        if ([string]::IsNullOrWhiteSpace($candidate)) {
            continue
        }

        if (Test-DotfilesCommandAvailable -Name $candidate) {
            return $candidate
        }
    }

    return $null
}

function Invoke-DotfilesEditor {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    $editor = Get-DotfilesEditorCommand

    if ([string]::IsNullOrWhiteSpace($editor)) {
        throw 'No editor command found. Set $env:EDITOR or install nano/notepad.'
    }

    & $editor $Path
}

function edit-profile {
    Invoke-DotfilesEditor -Path $PROFILE
}

function edit-wezterm {
    Invoke-DotfilesEditor -Path $global:DotfilesPaths.WezTermConfig
}
