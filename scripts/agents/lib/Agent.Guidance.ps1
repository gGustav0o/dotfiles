#requires -Version 7.0

Set-StrictMode -Version Latest

$script:AgentGuidanceStartMarker = '<!-- agent-repo:cxx-workflow:start -->'
$script:AgentGuidanceEndMarker = '<!-- agent-repo:cxx-workflow:end -->'

function Get-AgentGuidancePath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot
    )

    return Join-Path $RepositoryRoot 'AGENTS.md'
}

function New-AgentCxxWorkflowGuidanceBlock {
    [CmdletBinding()]
    param()

    $lines = @(
        $script:AgentGuidanceStartMarker
        '## C++ Agent Workflow'
        ''
        '- Start with `agent-repo doctor -Path .` and fix blocking checks before relying on generated state.'
        '- Keep CMake code intelligence atomic: `agent-repo ensure-presets -Path .`, then `agent-repo configure -Path .`, then `agent-repo publish-compile-commands -Path .`.'
        '- Treat root `compile_commands.json` as the clangd/Serena compile database. Refresh it after CMake, dependency, preset, or toolchain changes.'
        '- Validate code changes with `agent-repo build -Path .` and, when tests exist, `agent-repo test -Path .`.'
        '- Use `agent-repo serena-index -Path .` for symbol-level navigation after `compile_commands.json` is current.'
        '- Use `agent-repo graphify-update -Path .` for broad architecture and subsystem lookup. Treat Graphify as a routing map; source and build output remain authoritative.'
        $script:AgentGuidanceEndMarker
    )

    return $lines -join [Environment]::NewLine
}

function Get-AgentGuidanceBlockRange {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string] $Content
    )

    $comparison = [System.StringComparison]::Ordinal
    $startIndex = $Content.IndexOf($script:AgentGuidanceStartMarker, $comparison)
    $endIndex = if ($startIndex -lt 0) { -1 } else { $Content.IndexOf($script:AgentGuidanceEndMarker, $startIndex, $comparison) }

    return [pscustomobject]@{
        StartIndex = $startIndex
        EndIndex = $endIndex
        EndExclusive = if ($endIndex -lt 0) { -1 } else { $endIndex + $script:AgentGuidanceEndMarker.Length }
        HasStartMarker = $startIndex -ge 0
        HasEndMarker = $endIndex -ge 0
        HasCompleteBlock = $startIndex -ge 0 -and $endIndex -ge $startIndex
        HasBrokenBlock = ($startIndex -ge 0 -and $endIndex -lt 0) -or ($startIndex -lt 0 -and $Content.Contains($script:AgentGuidanceEndMarker))
    }
}

function Get-AgentGuidanceState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot
    )

    $path = Get-AgentGuidancePath -RepositoryRoot $RepositoryRoot
    $desiredBlock = New-AgentCxxWorkflowGuidanceBlock

    if (-not (Test-Path -LiteralPath $path)) {
        return [pscustomobject]@{
            Path = $path
            Exists = $false
            HasManagedBlock = $false
            HasBrokenManagedBlock = $false
            NeedsUpdate = $true
            DesiredBlock = $desiredBlock
            Detail = 'AGENTS.md is missing.'
        }
    }

    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        return [pscustomobject]@{
            Path = $path
            Exists = $true
            HasManagedBlock = $false
            HasBrokenManagedBlock = $true
            NeedsUpdate = $false
            DesiredBlock = $desiredBlock
            Detail = 'AGENTS.md path exists but is not a file.'
        }
    }

    $content = Get-Content -LiteralPath $path -Raw -ErrorAction Stop
    $range = Get-AgentGuidanceBlockRange -Content $content

    if ($range.HasBrokenBlock) {
        return [pscustomobject]@{
            Path = $path
            Exists = $true
            HasManagedBlock = $false
            HasBrokenManagedBlock = $true
            NeedsUpdate = $false
            DesiredBlock = $desiredBlock
            Detail = 'AGENTS.md contains an incomplete agent-repo managed block.'
        }
    }

    if (-not $range.HasCompleteBlock) {
        return [pscustomobject]@{
            Path = $path
            Exists = $true
            HasManagedBlock = $false
            HasBrokenManagedBlock = $false
            NeedsUpdate = $true
            DesiredBlock = $desiredBlock
            Detail = 'AGENTS.md exists without the agent-repo managed block.'
        }
    }

    $currentBlock = $content.Substring($range.StartIndex, $range.EndExclusive - $range.StartIndex)

    return [pscustomobject]@{
        Path = $path
        Exists = $true
        HasManagedBlock = $true
        HasBrokenManagedBlock = $false
        NeedsUpdate = $currentBlock -ne $desiredBlock
        DesiredBlock = $desiredBlock
        Detail = if ($currentBlock -eq $desiredBlock) { 'AGENTS.md managed block is up to date.' } else { 'AGENTS.md managed block exists but differs from the current template.' }
    }
}

function Merge-AgentGuidanceBlock {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string] $Content,

        [Parameter(Mandatory = $true)]
        [string] $DesiredBlock
    )

    $range = Get-AgentGuidanceBlockRange -Content $Content

    if ($range.HasBrokenBlock) {
        throw 'Cannot merge AGENTS.md because the managed block markers are incomplete.'
    }

    if ($range.HasCompleteBlock) {
        $before = $Content.Substring(0, $range.StartIndex)
        $after = $Content.Substring($range.EndExclusive)
        return $before + $DesiredBlock + $after
    }

    $separator = if ($Content.EndsWith("`n")) {
        [Environment]::NewLine
    }
    else {
        [Environment]::NewLine + [Environment]::NewLine
    }

    return $Content + $separator + $DesiredBlock + [Environment]::NewLine
}

function Set-AgentGuidanceFile {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot
    )

    $state = Get-AgentGuidanceState -RepositoryRoot $RepositoryRoot

    if ($state.HasBrokenManagedBlock) {
        return [pscustomobject]@{
            Id = 'agents-md'
            Status = 'blocked'
            Target = $state.Path
            Detail = $state.Detail
            BlockStatus = 'broken'
        }
    }

    if ($state.Exists -and -not $state.NeedsUpdate) {
        return [pscustomobject]@{
            Id = 'agents-md'
            Status = 'skipped'
            Target = $state.Path
            Detail = $state.Detail
            BlockStatus = 'current'
        }
    }

    $operation = if ($state.Exists) { 'Merge agent-repo managed guidance block' } else { 'Create AGENTS.md with agent-repo managed guidance block' }

    if (-not (Invoke-AgentShouldProcess -Cmdlet $PSCmdlet -Target $state.Path -Action $operation)) {
        return [pscustomobject]@{
            Id = 'agents-md'
            Status = 'would-apply'
            Target = $state.Path
            Detail = if ($state.Exists) { 'Would merge the agent-repo managed block into AGENTS.md.' } else { 'Would create AGENTS.md with the agent-repo managed block.' }
            BlockStatus = if ($state.HasManagedBlock) { 'would-update' } elseif ($state.Exists) { 'would-add' } else { 'would-create' }
        }
    }

    if ($state.Exists) {
        $content = Get-Content -LiteralPath $state.Path -Raw -ErrorAction Stop
        $updatedContent = Merge-AgentGuidanceBlock -Content $content -DesiredBlock $state.DesiredBlock
    }
    else {
        $updatedContent = $state.DesiredBlock + [Environment]::NewLine
    }

    Set-Content -LiteralPath $state.Path -Value $updatedContent -Encoding utf8

    $updatedState = Get-AgentGuidanceState -RepositoryRoot $RepositoryRoot

    return [pscustomobject]@{
        Id = 'agents-md'
        Status = if ($updatedState.Exists -and -not $updatedState.NeedsUpdate) { 'applied' } else { 'failed' }
        Target = $updatedState.Path
        Detail = if ($updatedState.Exists -and -not $updatedState.NeedsUpdate) { 'AGENTS.md contains the current agent-repo managed block.' } else { "AGENTS.md guidance verification failed: $($updatedState.Detail)" }
        BlockStatus = if ($updatedState.Exists -and -not $updatedState.NeedsUpdate) { 'current' } else { 'stale' }
    }
}
