<#
.SYNOPSIS
Runs focused tests for shared dotfiles extension helpers.

.DESCRIPTION
Validates command resolution and external command failure shaping without
touching live profile, terminal, or package-manager state.
#>
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptRoot = $PSScriptRoot

. (Join-Path $scriptRoot 'lib\links.ps1')
. (Join-Path $scriptRoot 'lib\extensions.ps1')

function Assert-ExtensionsTestTrue {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [bool] $Condition,

        [Parameter(Mandatory = $true)]
        [string] $Message
    )

    if (-not $Condition) {
        throw $Message
    }
}

function Assert-ExtensionsTestEqual {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        $Actual,

        [Parameter()]
        [AllowNull()]
        $Expected,

        [Parameter(Mandatory = $true)]
        [string] $Message
    )

    if ($Actual -ne $Expected) {
        throw "$Message Expected '$Expected', got '$Actual'."
    }
}

function Invoke-ExtensionsTest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [scriptblock] $Body
    )

    & $Body
    Write-Host "PASS $Name"
}

function New-ExtensionsFixtureRoot {
    [CmdletBinding()]
    param()

    $tempRoot = [System.IO.Path]::GetTempPath()
    $leaf = "dotfiles-extensions-test-$([System.Guid]::NewGuid().ToString('N'))"
    $path = Join-Path $tempRoot $leaf
    New-Item -ItemType Directory -Path $path -Force | Out-Null
    return $path
}

function Remove-ExtensionsFixtureRoot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path)) {
        return
    }

    $fullPath = [System.IO.Path]::GetFullPath($Path)
    $tempRoot = [System.IO.Path]::GetFullPath([System.IO.Path]::GetTempPath()).TrimEnd('\')
    $leaf = Split-Path -Leaf $fullPath

    if (
        $fullPath.StartsWith($tempRoot + '\', [System.StringComparison]::OrdinalIgnoreCase) -and
        $leaf.StartsWith('dotfiles-extensions-test-', [System.StringComparison]::OrdinalIgnoreCase)
    ) {
        Remove-Item -LiteralPath $fullPath -Recurse -Force
    }
}

$fixtureRoot = New-ExtensionsFixtureRoot
$originalLocalAppData = $env:LOCALAPPDATA
$originalPath = $env:PATH

try {
    Invoke-ExtensionsTest -Name 'resolves normal command' -Body {
        $result = Resolve-DotfilesExternalCommand -Name 'cmd.exe'

        Assert-ExtensionsTestTrue -Condition $result.Found -Message 'cmd.exe should be resolvable.'
        Assert-ExtensionsTestTrue -Condition (-not [string]::IsNullOrWhiteSpace($result.Source)) -Message 'Resolved command source should be populated.'
        Assert-ExtensionsTestTrue -Condition (-not (Test-DotfilesWindowsAppsCommandPath -Path $result.Source)) -Message 'Resolved command should not be a WindowsApps alias.'
        Assert-ExtensionsTestEqual -Actual $result.IsAdditionalPath -Expected $false -Message 'Normal command should not be marked as AdditionalPath.'
    }

    Invoke-ExtensionsTest -Name 'reports missing command' -Body {
        $name = "dotfiles-missing-$([System.Guid]::NewGuid().ToString('N'))"
        $result = Resolve-DotfilesExternalCommand -Name $name

        Assert-ExtensionsTestEqual -Actual $result.Found -Expected $false -Message 'Unknown command should not resolve.'
        Assert-ExtensionsTestTrue -Condition $result.Detail.Contains("Command '$name' is not available on PATH.") -Message 'Missing command detail should name the command.'
    }

    Invoke-ExtensionsTest -Name 'resolves additional path' -Body {
        $toolPath = Join-Path $fixtureRoot 'extra-tool.exe'
        Set-Content -LiteralPath $toolPath -Value '' -NoNewline

        $result = Resolve-DotfilesExternalCommand -Name "dotfiles-extra-$([System.Guid]::NewGuid().ToString('N'))" -AdditionalPath @($toolPath)

        Assert-ExtensionsTestEqual -Actual $result.Found -Expected $true -Message 'AdditionalPath executable should resolve.'
        Assert-ExtensionsTestEqual -Actual $result.IsAdditionalPath -Expected $true -Message 'AdditionalPath result should be marked.'
        Assert-ExtensionsTestEqual -Actual $result.Source -Expected ([System.IO.Path]::GetFullPath($toolPath)) -Message 'AdditionalPath source should be resolved.'
        Assert-ExtensionsTestTrue -Condition ($null -eq $result.Command) -Message 'AdditionalPath result should not carry a Get-Command object.'
    }

    Invoke-ExtensionsTest -Name 'skips WindowsApps aliases' -Body {
        $windowsApps = Join-Path $fixtureRoot 'Microsoft\WindowsApps'
        New-Item -ItemType Directory -Path $windowsApps -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $windowsApps 'dotfiles-fake-shim.cmd') -Value '@echo off' -NoNewline
        Set-Content -LiteralPath (Join-Path $windowsApps 'dotfiles-fake-shim.exe') -Value '' -NoNewline

        $env:LOCALAPPDATA = $fixtureRoot
        $env:PATH = "$windowsApps$([System.IO.Path]::PathSeparator)$originalPath"

        $result = Resolve-DotfilesExternalCommand -Name 'dotfiles-fake-shim'

        Assert-ExtensionsTestEqual -Actual $result.Found -Expected $false -Message 'WindowsApps-only shim should not resolve.'
        Assert-ExtensionsTestTrue -Condition ($result.SkippedWindowsAppsShims.Count -gt 0) -Message 'Skipped shim list should be populated.'
        Assert-ExtensionsTestTrue -Condition $result.Detail.Contains('Only WindowsApps app execution aliases were found') -Message 'Detail should explain skipped WindowsApps aliases.'
    }

    Invoke-ExtensionsTest -Name 'returns start failure result' -Body {
        $missingExecutable = Join-Path $fixtureRoot 'missing.exe'
        $result = Invoke-DotfilesExternalCommand -FilePath $missingExecutable -OutputMode Capture

        Assert-ExtensionsTestEqual -Actual $result.StartFailed -Expected $true -Message 'Missing executable should be reported as start failure.'
        Assert-ExtensionsTestTrue -Condition ($null -eq $result.ExitCode) -Message 'Start failure should not have an exit code.'
        Assert-ExtensionsTestEqual -Actual $result.TimedOut -Expected $false -Message 'Start failure should not be a timeout.'
        Assert-ExtensionsTestTrue -Condition (-not [string]::IsNullOrWhiteSpace($result.StartError)) -Message 'Start failure should include an error message.'
    }

    Invoke-ExtensionsTest -Name 'formats start failure detail' -Body {
        $detail = Format-DotfilesExternalCommandFailureDetail `
            -CommandName 'missing-tool' `
            -ExitCode $null `
            -StartFailed $true `
            -StartError 'boom'

        Assert-ExtensionsTestEqual -Actual $detail -Expected 'missing-tool failed to start: boom' -Message 'Start failure detail should be stable.'
    }
}
finally {
    $env:LOCALAPPDATA = $originalLocalAppData
    $env:PATH = $originalPath
    Remove-ExtensionsFixtureRoot -Path $fixtureRoot
}

Write-Host 'All extension helper tests passed.'
