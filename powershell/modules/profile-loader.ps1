# ----- PowerShell profile loader -----

function Test-DotfilesProfileDebugEnabled {
    return $env:DOTFILES_DEBUG -eq '1'
}

function Write-DotfilesProfileDebug {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Component,

        [Parameter(Mandatory = $true)]
        [string] $Message
    )

    if (Test-DotfilesProfileDebugEnabled) {
        Write-Warning "dotfiles[$Component]: $Message"
    }
}

function New-DotfilesProfileModuleSpec {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [string] $RelativePath,

        [Parameter()]
        [switch] $Required
    )

    return [pscustomobject]@{
        Name         = $Name
        RelativePath = $RelativePath
        Required     = [bool] $Required
    }
}

function Get-DotfilesProfileModuleSpecs {
    [CmdletBinding()]
    param()

    return @(
        New-DotfilesProfileModuleSpec -Name 'session' -RelativePath 'modules\session.ps1' -Required
        New-DotfilesProfileModuleSpec -Name 'environment' -RelativePath 'modules\environment.ps1' -Required
        New-DotfilesProfileModuleSpec -Name 'paths' -RelativePath 'modules\paths.ps1' -Required
        New-DotfilesProfileModuleSpec -Name 'java' -RelativePath 'modules\java.ps1'
        New-DotfilesProfileModuleSpec -Name 'system-status' -RelativePath 'modules\system-status.ps1'
        New-DotfilesProfileModuleSpec -Name 'encoding' -RelativePath 'modules\encoding.ps1'
        New-DotfilesProfileModuleSpec -Name 'psreadline' -RelativePath 'modules\psreadline.ps1'
        New-DotfilesProfileModuleSpec -Name 'terminal-icons' -RelativePath 'modules\terminal-icons.ps1'
        New-DotfilesProfileModuleSpec -Name 'convenience' -RelativePath 'modules\convenience.ps1'
        New-DotfilesProfileModuleSpec -Name 'aliases' -RelativePath 'modules\aliases.ps1'
        New-DotfilesProfileModuleSpec -Name 'unix-like' -RelativePath 'modules\unix-like.ps1'
        New-DotfilesProfileModuleSpec -Name 'visual-studio' -RelativePath 'modules\visual-studio.ps1'
        New-DotfilesProfileModuleSpec -Name 'oh-my-posh' -RelativePath 'modules\oh-my-posh.ps1'
        New-DotfilesProfileModuleSpec -Name 'dragon-pet-events' -RelativePath 'modules\dragon-pet-events.ps1'
        New-DotfilesProfileModuleSpec -Name 'dragon-pet-control' -RelativePath 'modules\dragon-pet-control.ps1'
        New-DotfilesProfileModuleSpec -Name 'splash' -RelativePath 'modules\splash.ps1'
    )
}

function Resolve-DotfilesProfileModulePath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $ProfileRoot,

        [Parameter(Mandatory = $true)]
        [string] $RelativePath
    )

    return Join-Path $ProfileRoot $RelativePath
}

function New-DotfilesProfileLoadResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [bool] $Required,

        [Parameter(Mandatory = $true)]
        [ValidateSet('loaded', 'missing', 'failed', 'skipped')]
        [string] $Status,

        [Parameter(Mandatory = $true)]
        [string] $Path,

        [Parameter()]
        [AllowEmptyString()]
        [string] $Detail = ''
    )

    return [pscustomobject]@{
        Name     = $Name
        Required = $Required
        Status   = $Status
        Path     = $Path
        Detail   = $Detail
    }
}

function New-DotfilesProfileLoadScriptBlock {
    [CmdletBinding()]
    param()

    return {
        param(
            [Parameter(Mandatory = $true)]
            [string] $ProfileRoot
        )

        $resolvedProfileRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ProfileRoot)
        $specs = Get-DotfilesProfileModuleSpecs
        $results = New-Object System.Collections.Generic.List[object]
        $requiredFailed = $false

        foreach ($spec in $specs) {
            $path = Resolve-DotfilesProfileModulePath -ProfileRoot $resolvedProfileRoot -RelativePath $spec.RelativePath

            if ($requiredFailed -and -not $spec.Required) {
                $result = New-DotfilesProfileLoadResult `
                    -Name $spec.Name `
                    -Required ([bool] $spec.Required) `
                    -Status 'skipped' `
                    -Path $path `
                    -Detail 'Skipped because a required profile module failed.'
                $results.Add($result)
                continue
            }

            if (-not (Test-Path -LiteralPath $path)) {
                $result = New-DotfilesProfileLoadResult `
                    -Name $spec.Name `
                    -Required ([bool] $spec.Required) `
                    -Status 'missing' `
                    -Path $path `
                    -Detail 'Module file does not exist.'
                $results.Add($result)
            }
            else {
                try {
                    . $path

                    $result = New-DotfilesProfileLoadResult `
                        -Name $spec.Name `
                        -Required ([bool] $spec.Required) `
                        -Status 'loaded' `
                        -Path $path
                    $results.Add($result)
                }
                catch {
                    $result = New-DotfilesProfileLoadResult `
                        -Name $spec.Name `
                        -Required ([bool] $spec.Required) `
                        -Status 'failed' `
                        -Path $path `
                        -Detail $_.Exception.Message
                    $results.Add($result)
                }
            }

            if ($result.Status -ne 'loaded') {
                Write-DotfilesProfileDebug -Component $result.Name -Message $result.Detail
            }

            if ($spec.Required -and $result.Status -ne 'loaded') {
                $requiredFailed = $true
            }
        }

        $global:DotfilesProfileLoadResults = @($results.ToArray())

        $blocking = @($global:DotfilesProfileLoadResults | Where-Object { $_.Required -and $_.Status -ne 'loaded' })

        if ($blocking.Count -gt 0) {
            Write-DotfilesProfileDebug -Component 'profile-loader' -Message 'Required profile module loading failed; optional modules were skipped.'
        }
    }
}
