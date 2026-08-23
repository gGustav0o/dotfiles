#requires -Version 7.0

Set-StrictMode -Version Latest

function Get-AgentGraphifyPaths {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot
    )

    return [pscustomobject]@{
        OutputDirectory = Join-Path $RepositoryRoot 'graphify-out'
        GraphFile = Join-Path $RepositoryRoot 'graphify-out\graph.json'
        ReportFile = Join-Path $RepositoryRoot 'graphify-out\GRAPH_REPORT.md'
    }
}

function Get-AgentGraphifyState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot
    )

    $paths = Get-AgentGraphifyPaths -RepositoryRoot $RepositoryRoot
    $graphExists = Test-Path -LiteralPath $paths.GraphFile -PathType Leaf
    $reportExists = Test-Path -LiteralPath $paths.ReportFile -PathType Leaf

    return [pscustomobject]@{
        OutputDirectory = $paths.OutputDirectory
        GraphFile = $paths.GraphFile
        ReportFile = $paths.ReportFile
        GraphExists = $graphExists
        ReportExists = $reportExists
        GraphStatus = if ($graphExists) { 'found' } else { 'missing' }
        ReportStatus = if ($reportExists) { 'found' } else { 'missing' }
        Detail = if ($graphExists) { 'graphify-out/graph.json exists.' } else { 'graphify-out/graph.json is missing.' }
    }
}

function Test-AgentGraphifyCommandReady {
    [CmdletBinding()]
    param()

    $graphify = Get-Command graphify -ErrorAction SilentlyContinue

    if ($null -eq $graphify) {
        return [pscustomobject]@{
            Ready = $false
            Source = ''
            Detail = "Command 'graphify' is not available on PATH."
        }
    }

    return [pscustomobject]@{
        Ready = $true
        Source = $graphify.Source
        Detail = "graphify is available on PATH: $($graphify.Source)"
    }
}

function Get-AgentGraphifyUpdateCommand {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('create', 'update')]
        [string] $Mode
    )

    if ($Mode -eq 'create') {
        return [pscustomobject]@{
            Display = 'graphify extract . --code-only'
            Arguments = @('extract', '.', '--code-only')
        }
    }

    return [pscustomobject]@{
        Display = 'graphify update .'
        Arguments = @('update', '.')
    }
}

function Invoke-AgentGraphifyUpdate {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot,

        [Parameter(Mandatory = $true)]
        [ValidateSet('create', 'update')]
        [string] $Mode
    )

    $state = Get-AgentGraphifyState -RepositoryRoot $RepositoryRoot
    $command = Get-AgentGraphifyUpdateCommand -Mode $Mode
    $graphify = Test-AgentGraphifyCommandReady

    if (-not $graphify.Ready) {
        return [pscustomobject]@{
            Id = 'graphify-graph'
            Status = 'failed'
            Target = $state.GraphFile
            Detail = $graphify.Detail
            Command = $command.Display
            GraphStatus = $state.GraphStatus
            ReportStatus = $state.ReportStatus
            ExitCode = $null
        }
    }

    if (-not (Invoke-AgentShouldProcess -Cmdlet $PSCmdlet -Target $RepositoryRoot -Action $command.Display)) {
        return [pscustomobject]@{
            Id = 'graphify-graph'
            Status = 'would-apply'
            Target = $state.GraphFile
            Detail = "Would run $($command.Display) in the repository root."
            Command = $command.Display
            GraphStatus = $state.GraphStatus
            ReportStatus = $state.ReportStatus
            ExitCode = $null
        }
    }

    Push-Location $RepositoryRoot

    try {
        $result = Invoke-DotfilesExternalCommand `
            -FilePath $graphify.Source `
            -ArgumentList $command.Arguments `
            -OutputMode Inherit `
            -TimeoutSeconds 3600
    }
    finally {
        Pop-Location
    }

    $updatedState = Get-AgentGraphifyState -RepositoryRoot $RepositoryRoot

    if ($result.TimedOut -or $result.ExitCode -ne 0) {
        return [pscustomobject]@{
            Id = 'graphify-graph'
            Status = 'failed'
            Target = $updatedState.GraphFile
            Detail = if ($result.TimedOut) { 'Graphify command timed out.' } else { "Graphify command failed with exit code $($result.ExitCode)." }
            Command = $command.Display
            GraphStatus = $updatedState.GraphStatus
            ReportStatus = $updatedState.ReportStatus
            ExitCode = $result.ExitCode
        }
    }

    if ($updatedState.GraphExists) {
        return [pscustomobject]@{
            Id = 'graphify-graph'
            Status = 'applied'
            Target = $updatedState.GraphFile
            Detail = 'Graphify command completed and graphify-out/graph.json exists.'
            Command = $command.Display
            GraphStatus = $updatedState.GraphStatus
            ReportStatus = $updatedState.ReportStatus
            ExitCode = $result.ExitCode
        }
    }

    return [pscustomobject]@{
        Id = 'graphify-graph'
        Status = 'failed'
        Target = $updatedState.GraphFile
        Detail = 'Graphify command completed, but graphify-out/graph.json was not found.'
        Command = $command.Display
        GraphStatus = $updatedState.GraphStatus
        ReportStatus = $updatedState.ReportStatus
        ExitCode = $result.ExitCode
    }
}
