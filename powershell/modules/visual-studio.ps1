# ----- Visual Studio Developer Shell -----

function Get-DotfilesVsWherePath {
    [CmdletBinding()]
    param()

    $command = Get-Command vswhere.exe -ErrorAction SilentlyContinue

    if ($null -ne $command) {
        return $command.Source
    }

    $installerPath = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'

    if (Test-Path -LiteralPath $installerPath) {
        return $installerPath
    }

    return $null
}

function Get-DotfilesVisualStudioInstallationPath {
    [CmdletBinding()]
    param(
        [Parameter()]
        [string] $InstallationPath,

        [Parameter()]
        [string] $VsWherePath = (Get-DotfilesVsWherePath),

        [Parameter()]
        [switch] $Prerelease,

        [Parameter()]
        [switch] $RequireNativeTools
    )

    if (-not [string]::IsNullOrWhiteSpace($InstallationPath)) {
        $resolved = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($InstallationPath)

        if (-not (Test-Path -LiteralPath $resolved)) {
            throw "Visual Studio installation path does not exist: $resolved"
        }

        return $resolved
    }

    if ([string]::IsNullOrWhiteSpace($VsWherePath) -or -not (Test-Path -LiteralPath $VsWherePath)) {
        throw 'Cannot find vswhere.exe. Install Visual Studio Installer or add vswhere.exe to PATH.'
    }

    $arguments = @(
        '-latest'
        '-products', '*'
        '-property', 'installationPath'
    )

    if ($Prerelease) {
        $arguments += '-prerelease'
    }

    if ($RequireNativeTools) {
        $arguments += @('-requires', 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64')
    }

    $path = (& $VsWherePath @arguments | Select-Object -First 1)

    if ([string]::IsNullOrWhiteSpace($path)) {
        $detail = if ($RequireNativeTools) {
            ' with the C++ native tools component'
        }
        else {
            ''
        }

        throw "Cannot find a Visual Studio installation$detail."
    }

    return $path
}

function Import-DotfilesVisualStudioDevShellModule {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $InstallationPath
    )

    $modulePath = Join-Path $InstallationPath 'Common7\Tools\Microsoft.VisualStudio.DevShell.dll'

    if (-not (Test-Path -LiteralPath $modulePath)) {
        throw "Visual Studio Developer PowerShell module is missing: $modulePath"
    }

    Import-Module $modulePath -ErrorAction Stop
}

function Enter-DotfilesVisualStudioDeveloperShell {
    [CmdletBinding()]
    param(
        [Parameter()]
        [ValidateSet('x86', 'amd64', 'x64', 'arm', 'arm64')]
        [string] $Arch = 'x64',

        [Parameter()]
        [ValidateSet('x86', 'amd64', 'x64', 'arm64')]
        [string] $HostArch = 'x64',

        [Parameter()]
        [string] $InstallationPath,

        [Parameter()]
        [string] $VsWherePath = (Get-DotfilesVsWherePath),

        [Parameter()]
        [switch] $Prerelease,

        [Parameter()]
        [switch] $NoNativeToolsRequirement,

        [Parameter()]
        [switch] $NoLogo,

        [Parameter()]
        [switch] $PassThru
    )

    $vsPath = Get-DotfilesVisualStudioInstallationPath `
        -InstallationPath $InstallationPath `
        -VsWherePath $VsWherePath `
        -Prerelease:$Prerelease `
        -RequireNativeTools:(!$NoNativeToolsRequirement)

    Import-DotfilesVisualStudioDevShellModule -InstallationPath $vsPath

    $arguments = @{
        VsInstallPath         = $vsPath
        SkipAutomaticLocation = $true
        Arch                  = $Arch
        HostArch              = $HostArch
    }

    if ($NoLogo) {
        $arguments.DevCmdArguments = '-no_logo'
    }

    Enter-VsDevShell @arguments

    $global:DotfilesVisualStudioDeveloperShell = [pscustomobject]@{
        InstallationPath = $vsPath
        Arch             = $Arch
        HostArch         = $HostArch
        Version          = $env:VSCMD_VER
    }

    if ($PassThru) {
        return $global:DotfilesVisualStudioDeveloperShell
    }
}

function vsdev {
    [CmdletBinding()]
    param(
        [Parameter()]
        [ValidateSet('x86', 'amd64', 'x64', 'arm', 'arm64')]
        [string] $Arch = 'x64',

        [Parameter()]
        [ValidateSet('x86', 'amd64', 'x64', 'arm64')]
        [string] $HostArch = 'x64',

        [Parameter()]
        [string] $InstallationPath,

        [Parameter()]
        [switch] $Prerelease,

        [Parameter()]
        [switch] $NoNativeToolsRequirement,

        [Parameter()]
        [switch] $NoLogo,

        [Parameter()]
        [switch] $PassThru
    )

    Enter-DotfilesVisualStudioDeveloperShell `
        -Arch $Arch `
        -HostArch $HostArch `
        -InstallationPath $InstallationPath `
        -Prerelease:$Prerelease `
        -NoNativeToolsRequirement:$NoNativeToolsRequirement `
        -NoLogo:$NoLogo `
        -PassThru:$PassThru
}
