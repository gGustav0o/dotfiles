#requires -Version 7.0

Set-StrictMode -Version Latest

function Get-AgentSerenaProjectPaths {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot
    )

    return [pscustomobject]@{
        Directory = Join-Path $RepositoryRoot '.serena'
        ProjectFile = Join-Path $RepositoryRoot '.serena\project.yml'
    }
}

function Get-AgentSerenaProjectState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot
    )

    $paths = Get-AgentSerenaProjectPaths -RepositoryRoot $RepositoryRoot
    $projectFileExists = Test-Path -LiteralPath $paths.ProjectFile -PathType Leaf

    return [pscustomobject]@{
        Directory = $paths.Directory
        ProjectFile = $paths.ProjectFile
        ProjectFileExists = $projectFileExists
        Status = if ($projectFileExists) { 'found' } else { 'missing' }
        Detail = if ($projectFileExists) { '.serena/project.yml exists.' } else { '.serena/project.yml is missing.' }
    }
}

function Test-AgentSerenaCommandReady {
    [CmdletBinding()]
    param()

    $serena = Get-Command serena -ErrorAction SilentlyContinue

    if ($null -eq $serena) {
        return [pscustomobject]@{
            Ready = $false
            Source = ''
            Detail = "Command 'serena' is not available on PATH."
        }
    }

    return [pscustomobject]@{
        Ready = $true
        Source = $serena.Source
        Detail = "serena is available on PATH: $($serena.Source)"
    }
}

function Get-AgentSerenaProjectIndexCommand {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('create-index', 'index')]
        [string] $Mode
    )

    if ($Mode -eq 'create-index') {
        return [pscustomobject]@{
            Display = 'serena project create --index'
            Arguments = @('project', 'create', '--index')
        }
    }

    return [pscustomobject]@{
        Display = 'serena project index'
        Arguments = @('project', 'index')
    }
}

function Invoke-AgentSerenaProjectIndex {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot,

        [Parameter(Mandatory = $true)]
        [ValidateSet('create-index', 'index')]
        [string] $Mode
    )

    $state = Get-AgentSerenaProjectState -RepositoryRoot $RepositoryRoot
    $command = Get-AgentSerenaProjectIndexCommand -Mode $Mode
    $serena = Test-AgentSerenaCommandReady

    if (-not $serena.Ready) {
        return [pscustomobject]@{
            Id = 'serena-project'
            Status = 'failed'
            Target = $state.ProjectFile
            Detail = $serena.Detail
            Command = $command.Display
            ProjectStatus = $state.Status
            ExitCode = $null
        }
    }

    if (-not (Invoke-AgentShouldProcess -Cmdlet $PSCmdlet -Target $RepositoryRoot -Action $command.Display)) {
        return [pscustomobject]@{
            Id = 'serena-project'
            Status = 'would-apply'
            Target = $state.ProjectFile
            Detail = "Would run $($command.Display) in the repository root."
            Command = $command.Display
            ProjectStatus = $state.Status
            ExitCode = $null
        }
    }

    Push-Location $RepositoryRoot

    try {
        $result = Invoke-DotfilesExternalCommand `
            -FilePath $serena.Source `
            -ArgumentList $command.Arguments `
            -OutputMode Inherit `
            -TimeoutSeconds 1800
    }
    finally {
        Pop-Location
    }

    $updatedState = Get-AgentSerenaProjectState -RepositoryRoot $RepositoryRoot

    if ($result.TimedOut -or $result.ExitCode -ne 0) {
        return [pscustomobject]@{
            Id = 'serena-project'
            Status = 'failed'
            Target = $updatedState.ProjectFile
            Detail = if ($result.TimedOut) { 'Serena project indexing timed out.' } else { "Serena project indexing failed with exit code $($result.ExitCode)." }
            Command = $command.Display
            ProjectStatus = $updatedState.Status
            ExitCode = $result.ExitCode
        }
    }

    if ($updatedState.ProjectFileExists) {
        return [pscustomobject]@{
            Id = 'serena-project'
            Status = 'applied'
            Target = $updatedState.ProjectFile
            Detail = 'Serena project index command completed and .serena/project.yml exists.'
            Command = $command.Display
            ProjectStatus = $updatedState.Status
            ExitCode = $result.ExitCode
        }
    }

    return [pscustomobject]@{
        Id = 'serena-project'
        Status = 'failed'
        Target = $updatedState.ProjectFile
        Detail = 'Serena command completed, but .serena/project.yml was not found.'
        Command = $command.Display
        ProjectStatus = $updatedState.Status
        ExitCode = $result.ExitCode
    }
}
