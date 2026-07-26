#requires -Version 7.0

Set-StrictMode -Version Latest

$script:AgentVisualStudioRepositoryRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$script:AgentVisualStudioModulePath = Join-Path $script:AgentVisualStudioRepositoryRoot 'powershell\modules\visual-studio.ps1'

if (-not (Test-Path -LiteralPath $script:AgentVisualStudioModulePath)) {
    throw "Visual Studio helper module is missing: $script:AgentVisualStudioModulePath"
}

. $script:AgentVisualStudioModulePath

function Get-AgentEnvironmentVariableState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string[]] $Name
    )

    $missing = @(
        foreach ($item in $Name) {
            $value = [System.Environment]::GetEnvironmentVariable($item, 'Process')

            if ([string]::IsNullOrWhiteSpace($value)) {
                $item
            }
        }
    )

    return [pscustomobject]@{
        Missing = $missing
        Complete = $missing.Count -eq 0
    }
}

function Get-AgentVisualStudioNativeToolsState {
    [CmdletBinding()]
    param()

    $cl = Get-Command cl -ErrorAction SilentlyContinue
    $link = Get-Command link -ErrorAction SilentlyContinue
    $environment = Get-AgentEnvironmentVariableState -Name @('INCLUDE', 'LIB', 'LIBPATH')
    $isDevShellMarked = -not [string]::IsNullOrWhiteSpace($env:VSCMD_VER)
    $isDevShellComplete = $isDevShellMarked -and $null -ne $cl -and $null -ne $link -and $environment.Complete

    $vsWherePath = Get-DotfilesVsWherePath
    $visualStudioPath = $null
    $nativeToolsPath = $null
    $discoveryDetail = $null

    if (-not [string]::IsNullOrWhiteSpace($vsWherePath)) {
        try {
            $visualStudioPath = Get-DotfilesVisualStudioInstallationPath -VsWherePath $vsWherePath
        }
        catch {
            $discoveryDetail = $_.Exception.Message
        }

        try {
            $nativeToolsPath = Get-DotfilesVisualStudioInstallationPath -VsWherePath $vsWherePath -RequireNativeTools
        }
        catch {
            if ([string]::IsNullOrWhiteSpace($discoveryDetail)) {
                $discoveryDetail = $_.Exception.Message
            }
        }
    }

    if ($isDevShellComplete) {
        return [pscustomobject]@{
            Status = 'found'
            Source = $cl.Source
            Version = $env:VSCMD_VER
            Detail = "Visual Studio Developer Shell is active. cl: $($cl.Source)"
            InstallKind = 'none'
            InstallHint = ''
            RemediationCommand = ''
            VsWherePath = $vsWherePath
            InstallationPath = $nativeToolsPath
            ClPath = $cl.Source
            LinkPath = $link.Source
        }
    }

    if ($isDevShellMarked) {
        $missingParts = @()

        if ($null -eq $cl) {
            $missingParts += 'cl'
        }

        if ($null -eq $link) {
            $missingParts += 'link'
        }

        foreach ($name in $environment.Missing) {
            $missingParts += $name
        }

        return [pscustomobject]@{
            Status = 'partial'
            Source = $nativeToolsPath
            Version = $env:VSCMD_VER
            Detail = "Developer Shell marker is present, but this process is missing: $($missingParts -join ', ')."
            InstallKind = 'visual-studio'
            InstallHint = 'Re-enter the Visual Studio Developer Shell for this PowerShell session.'
            RemediationCommand = 'vsdev'
            VsWherePath = $vsWherePath
            InstallationPath = $nativeToolsPath
            ClPath = if ($null -eq $cl) { $null } else { $cl.Source }
            LinkPath = if ($null -eq $link) { $null } else { $link.Source }
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($nativeToolsPath)) {
        return [pscustomobject]@{
            Status = 'available-not-active'
            Source = $nativeToolsPath
            Version = ''
            Detail = 'Visual Studio with C++ native tools is installed, but the current shell is not a Developer Shell.'
            InstallKind = 'visual-studio'
            InstallHint = 'Run vsdev in the current PowerShell session.'
            RemediationCommand = 'vsdev'
            VsWherePath = $vsWherePath
            InstallationPath = $nativeToolsPath
            ClPath = $null
            LinkPath = $null
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($visualStudioPath)) {
        return [pscustomobject]@{
            Status = 'missing-workload'
            Source = $visualStudioPath
            Version = ''
            Detail = 'Visual Studio is installed, but the C++ native tools workload/component was not found.'
            InstallKind = 'visual-studio'
            InstallHint = 'Install the Desktop development with C++ workload or the VC.Tools.x86.x64 component in Visual Studio Installer.'
            RemediationCommand = ''
            VsWherePath = $vsWherePath
            InstallationPath = $visualStudioPath
            ClPath = $null
            LinkPath = $null
        }
    }

    if ([string]::IsNullOrWhiteSpace($vsWherePath)) {
        return [pscustomobject]@{
            Status = 'missing'
            Source = ''
            Version = ''
            Detail = 'vswhere.exe was not found; Visual Studio discovery is unavailable.'
            InstallKind = 'visual-studio'
            InstallHint = 'Install Visual Studio Build Tools or Visual Studio Community with Desktop development with C++.'
            RemediationCommand = ''
            VsWherePath = ''
            InstallationPath = ''
            ClPath = $null
            LinkPath = $null
        }
    }

    return [pscustomobject]@{
        Status = 'missing'
        Source = $vsWherePath
        Version = ''
        Detail = if ([string]::IsNullOrWhiteSpace($discoveryDetail)) { 'No Visual Studio installation was found.' } else { $discoveryDetail }
        InstallKind = 'visual-studio'
        InstallHint = 'Install Visual Studio Build Tools or Visual Studio Community with Desktop development with C++.'
        RemediationCommand = ''
        VsWherePath = $vsWherePath
        InstallationPath = ''
        ClPath = $null
        LinkPath = $null
    }
}
