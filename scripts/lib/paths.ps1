Set-StrictMode -Version Latest

function Get-DotfilesRepositoryRoot {
    [CmdletBinding()]
    param(
        [Parameter()]
        [string] $FromPath = $PSScriptRoot
    )

    $startPath = Resolve-DotfilesFullPath -Path $FromPath
    $item = Get-Item -LiteralPath $startPath -Force -ErrorAction SilentlyContinue

    if ($null -eq $item) {
        $item = Get-Item -LiteralPath (Split-Path -Parent $startPath) -Force
    }

    if (-not $item.PSIsContainer) {
        $item = $item.Directory
    }

    while ($null -ne $item) {
        $hasGit = Test-Path -LiteralPath (Join-Path $item.FullName '.git')
        $hasPowerShell = Test-Path -LiteralPath (Join-Path $item.FullName 'powershell')
        $hasWezTerm = Test-Path -LiteralPath (Join-Path $item.FullName 'wezterm')
        $hasScripts = Test-Path -LiteralPath (Join-Path $item.FullName 'scripts')

        if ($hasGit -or ($hasPowerShell -and $hasWezTerm -and $hasScripts)) {
            return $item.FullName
        }

        $item = $item.Parent
    }

    throw "Unable to locate dotfiles repository root from '$FromPath'."
}

function Get-DotfilesSourcePaths {
    [CmdletBinding()]
    param(
        [Parameter()]
        [string] $RepositoryRoot = (Get-DotfilesRepositoryRoot)
    )

    $root = Resolve-DotfilesFullPath -Path $RepositoryRoot

    return [pscustomobject]@{
        Root             = $root
        PowerShell       = Join-Path $root 'powershell'
        PowerShellProfile = Join-Path $root 'powershell\Microsoft.PowerShell_profile.ps1'
        Scripts          = Join-Path $root 'scripts'
        WezTerm          = Join-Path $root 'wezterm'
        WezTermConfig    = Join-Path $root 'wezterm\wezterm.lua'
        OhMyPosh         = Join-Path $root 'oh-my-posh'
        OhMyPoshConfig   = Join-Path $root 'oh-my-posh\obsidian-violet-compact.omp.json'
        Media            = Join-Path $root 'media'
        TerminalTheme    = Join-Path $root 'media\terminal-themes\nagatoro_dark.png'
    }
}

function Get-DotfilesInstallTargets {
    [CmdletBinding()]
    param(
        [Parameter()]
        [string] $HomePath = $HOME,

        [Parameter()]
        [string] $PowerShellProfile = $PROFILE.CurrentUserCurrentHost,

        [Parameter()]
        [string] $WezTermConfigFile = $env:WEZTERM_CONFIG_FILE
    )

    $configRoot = Join-Path $HomePath '.config'
    $wezTermEntrypoint = if ([string]::IsNullOrWhiteSpace($WezTermConfigFile)) {
        Join-Path $HomePath '.wezterm.lua'
    }
    else {
        Resolve-DotfilesFullPath -Path $WezTermConfigFile
    }

    return [pscustomobject]@{
        ConfigRoot        = $configRoot
        WezTerm           = Join-Path $configRoot 'wezterm'
        WezTermConfig     = Join-Path $configRoot 'wezterm\wezterm.lua'
        WezTermEntrypoint = $wezTermEntrypoint
        OhMyPosh          = Join-Path $configRoot 'oh-my-posh'
        OhMyPoshConfig    = Join-Path $configRoot 'oh-my-posh\obsidian-violet-compact.omp.json'
        PowerShellProfile = $PowerShellProfile
    }
}

function Get-DotfilesPathSet {
    [CmdletBinding()]
    param(
        [Parameter()]
        [string] $RepositoryRoot = (Get-DotfilesRepositoryRoot),

        [Parameter()]
        [string] $HomePath = $HOME,

        [Parameter()]
        [string] $PowerShellProfile = $PROFILE.CurrentUserCurrentHost,

        [Parameter()]
        [string] $WezTermConfigFile = $env:WEZTERM_CONFIG_FILE
    )

    return [pscustomobject]@{
        Source  = Get-DotfilesSourcePaths -RepositoryRoot $RepositoryRoot
        Install = Get-DotfilesInstallTargets -HomePath $HomePath -PowerShellProfile $PowerShellProfile -WezTermConfigFile $WezTermConfigFile
    }
}
