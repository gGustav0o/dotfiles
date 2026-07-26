#requires -Version 7.0

Set-StrictMode -Version Latest

function New-AgentRepoPlanStep {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Id,

        [Parameter(Mandatory = $true)]
        [ValidateSet('would-run', 'would-create', 'would-merge', 'skipped', 'blocked')]
        [string] $Status,

        [Parameter()]
        [AllowEmptyString()]
        [string] $Target = '',

        [Parameter()]
        [AllowEmptyString()]
        [string] $Detail = '',

        [Parameter()]
        [AllowEmptyString()]
        [string] $Command = ''
    )

    return [pscustomobject]@{
        Id = $Id
        Status = $Status
        Target = $Target
        Detail = $Detail
        Command = $Command
    }
}

function Get-AgentRepoDoctorResultById {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object[]] $Result,

        [Parameter(Mandatory = $true)]
        [string] $Id
    )

    return @($Result | Where-Object { $_.Id -eq $Id } | Select-Object -First 1)
}

function Get-AgentRepoInitCppPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $RepositoryDoctor,

        [Parameter(Mandatory = $true)]
        [object] $HostSummary,

        [Parameter(Mandatory = $true)]
        [object[]] $DoctorResults
    )

    $steps = New-Object System.Collections.Generic.List[object]
    $repositoryRoot = $RepositoryDoctor.RepositoryRoot

    if (-not $RepositoryDoctor.Shape.HasCMakeLists) {
        $steps.Add((New-AgentRepoPlanStep `
            -Id 'preflight' `
            -Status 'blocked' `
            -Target $repositoryRoot `
            -Detail 'CMakeLists.txt is missing; C++/CMake onboarding is not applicable.'))

        return @($steps.ToArray())
    }

    if (-not $HostSummary.Ready) {
        $steps.Add((New-AgentRepoPlanStep `
            -Id 'host-tools' `
            -Status 'blocked' `
            -Target $repositoryRoot `
            -Detail $HostSummary.Summary.Detail `
            -Command 'scripts/agents/agent-tools.ps1 doctor -OfferInstall'))

        return @($steps.ToArray())
    }

    $presetPlan = Get-AgentCodeIntelPresetPlan `
        -RepositoryRoot $repositoryRoot `
        -IsCMakeProject:$RepositoryDoctor.Shape.HasCMakeLists `
        -RequiresVcpkg:$RepositoryDoctor.Shape.HasVcpkgManifest

    $steps.Add((New-AgentRepoPlanStep `
        -Id 'cmake-presets' `
        -Status $presetPlan.Status `
        -Target $presetPlan.Target `
        -Detail $presetPlan.Detail `
        -Command $presetPlan.Command))

    if ($presetPlan.Status -eq 'blocked') {
        return @($steps.ToArray())
    }

    $steps.Add((New-AgentRepoPlanStep `
        -Id 'cmake-configure' `
        -Status 'would-run' `
        -Target (Join-Path $repositoryRoot 'build\code-intel') `
        -Detail 'Would configure the code-intel build tree with the code-intel preset.' `
        -Command 'cmake --preset code-intel'))

    $steps.Add((New-AgentRepoPlanStep `
        -Id 'copy-compile-commands' `
        -Status 'would-run' `
        -Target (Join-Path $repositoryRoot 'compile_commands.json') `
        -Detail 'Would copy build/code-intel/compile_commands.json to repository root after configure.' `
        -Command 'Copy-Item build\code-intel\compile_commands.json compile_commands.json -Force'))

    $serenaProject = Get-AgentRepoDoctorResultById -Result $DoctorResults -Id 'serena-project'
    $serenaStatus = if ($serenaProject.Count -gt 0 -and $serenaProject[0].Status -eq 'found') { 'would-run' } else { 'would-create' }
    $serenaCommand = if ($serenaStatus -eq 'would-create') { 'serena project create --index' } else { 'serena project index' }

    $steps.Add((New-AgentRepoPlanStep `
        -Id 'serena-project' `
        -Status $serenaStatus `
        -Target (Join-Path $repositoryRoot '.serena\project.yml') `
        -Detail 'Would create or update Serena project index after compile_commands.json is available.' `
        -Command $serenaCommand))

    $graphifyGraph = Get-AgentRepoDoctorResultById -Result $DoctorResults -Id 'graphify-graph'
    $graphifyStatus = if ($graphifyGraph.Count -gt 0 -and $graphifyGraph[0].Status -eq 'found') { 'would-run' } else { 'would-create' }
    $graphifyCommand = if ($graphifyStatus -eq 'would-create') { 'graphify extract . --code-only' } else { 'graphify update .' }

    $steps.Add((New-AgentRepoPlanStep `
        -Id 'graphify-graph' `
        -Status $graphifyStatus `
        -Target (Join-Path $repositoryRoot 'graphify-out\graph.json') `
        -Detail 'Would create or update the Graphify graph for scoped subsystem lookup.' `
        -Command $graphifyCommand))

    $agentsMd = Get-AgentRepoDoctorResultById -Result $DoctorResults -Id 'agents-md'
    $steps.Add((New-AgentRepoPlanStep `
        -Id 'agents-md' `
        -Status $(if ($agentsMd.Count -gt 0 -and $agentsMd[0].Status -eq 'found') { 'skipped' } else { 'would-create' }) `
        -Target (Join-Path $repositoryRoot 'AGENTS.md') `
        -Detail $(if ($agentsMd.Count -gt 0 -and $agentsMd[0].Status -eq 'found') { 'AGENTS.md already exists; no automatic merge is planned yet.' } else { 'Would add concise project agent guidance after explicit confirmation in a later implementation step.' }) `
        -Command ''))

    return @($steps.ToArray())
}

function Invoke-AgentRepoInitCppPlan {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [object] $RepositoryDoctor,

        [Parameter(Mandatory = $true)]
        [object[]] $Plan
    )

    $results = New-Object System.Collections.Generic.List[object]
    $cmakePresetsStep = @($Plan | Where-Object { $_.Id -eq 'cmake-presets' } | Select-Object -First 1)

    if ($cmakePresetsStep.Count -eq 0) {
        return @($results.ToArray())
    }

    $step = $cmakePresetsStep[0]

    switch ($step.Status) {
        'would-create' {
            $results.Add((Set-AgentCodeIntelPresetsFile `
                -RepositoryRoot $RepositoryDoctor.RepositoryRoot `
                -PlanStatus $step.Status `
                -RequiresVcpkg:$RepositoryDoctor.Shape.HasVcpkgManifest `
                -WhatIf:$WhatIfPreference))
        }

        'would-merge' {
            $results.Add((Set-AgentCodeIntelPresetsFile `
                -RepositoryRoot $RepositoryDoctor.RepositoryRoot `
                -PlanStatus $step.Status `
                -RequiresVcpkg:$RepositoryDoctor.Shape.HasVcpkgManifest `
                -WhatIf:$WhatIfPreference))
        }

        'skipped' {
            $results.Add([pscustomobject]@{
                Id = 'cmake-presets'
                Status = 'skipped'
                Target = $step.Target
                Detail = $step.Detail
            })
        }

        default {
            $results.Add([pscustomobject]@{
                Id = 'cmake-presets'
                Status = 'blocked'
                Target = $step.Target
                Detail = $step.Detail
            })
        }
    }

    return @($results.ToArray())
}
