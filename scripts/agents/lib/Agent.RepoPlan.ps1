#requires -Version 7.0

Set-StrictMode -Version Latest

function New-AgentRepoPlanStep {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Id,

        [Parameter(Mandatory = $true)]
        [ValidateSet('would-run', 'would-create', 'would-merge', 'would-copy', 'skipped', 'blocked')]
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

    foreach ($step in Get-AgentRepoEnsurePresetsPlan -RepositoryDoctor $RepositoryDoctor) {
        $steps.Add($step)
    }

    $cmakePresetsStep = Get-AgentRepoPlanStepById -Plan @($steps.ToArray()) -Id 'cmake-presets'

    if ($cmakePresetsStep.Count -gt 0 -and $cmakePresetsStep[0].Status -eq 'blocked') {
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

    $steps.Add((New-AgentRepoPlanStep `
        -Id 'cmake-configure' `
        -Status 'would-run' `
        -Target (Join-Path $repositoryRoot 'build\code-intel') `
        -Detail 'Would configure the code-intel build tree with the code-intel preset.' `
        -Command 'cmake --preset code-intel'))

    $steps.Add((New-AgentRepoPlanStep `
        -Id 'copy-compile-commands' `
        -Status 'would-copy' `
        -Target (Join-Path $repositoryRoot 'compile_commands.json') `
        -Detail 'Would copy build/code-intel/compile_commands.json to repository root after configure.' `
        -Command 'Copy-Item build\code-intel\compile_commands.json compile_commands.json -Force'))

    $steps.Add((New-AgentRepoPlanStep `
        -Id 'cmake-build' `
        -Status 'would-run' `
        -Target (Join-Path $repositoryRoot 'build\code-intel') `
        -Detail 'Would build the code-intel preset after configure succeeds.' `
        -Command 'cmake --build --preset code-intel'))

    $steps.Add((New-AgentRepoPlanStep `
        -Id 'cmake-test' `
        -Status 'would-run' `
        -Target (Join-Path $repositoryRoot 'build\code-intel') `
        -Detail 'Would run the code-intel CTest preset after build succeeds.' `
        -Command 'ctest --preset code-intel'))

    $serenaProject = Get-AgentRepoDoctorResultById -Result $DoctorResults -Id 'serena-project'
    $serenaStatus = if ($serenaProject.Count -gt 0 -and $serenaProject[0].Status -eq 'found') { 'would-run' } else { 'would-create' }

    $steps.Add((New-AgentRepoPlanStep `
        -Id 'serena-project' `
        -Status $serenaStatus `
        -Target (Join-Path $repositoryRoot '.serena\project.yml') `
        -Detail 'Would create or update Serena project index after root compile_commands.json is available.' `
        -Command "agent-repo serena-index -Path `"$repositoryRoot`""))

    $graphifyGraph = Get-AgentRepoDoctorResultById -Result $DoctorResults -Id 'graphify-graph'
    $graphifyStatus = if ($graphifyGraph.Count -gt 0 -and $graphifyGraph[0].Status -eq 'found') { 'would-run' } else { 'would-create' }

    $steps.Add((New-AgentRepoPlanStep `
        -Id 'graphify-graph' `
        -Status $graphifyStatus `
        -Target (Join-Path $repositoryRoot 'graphify-out\graph.json') `
        -Detail 'Would create or update the Graphify graph for scoped subsystem lookup.' `
        -Command "agent-repo graphify-update -Path `"$repositoryRoot`""))

    foreach ($step in Get-AgentRepoEnsureAgentsMdPlan -RepositoryDoctor $RepositoryDoctor) {
        $steps.Add($step)
    }

    return @($steps.ToArray())
}

function Get-AgentRepoEnsurePresetsPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $RepositoryDoctor
    )

    $repositoryRoot = $RepositoryDoctor.RepositoryRoot

    if (-not $RepositoryDoctor.Shape.HasCMakeLists) {
        return @(
            New-AgentRepoPlanStep `
                -Id 'cmake-presets' `
                -Status 'blocked' `
                -Target (Join-Path $repositoryRoot 'CMakePresets.json') `
                -Detail 'CMakeLists.txt is missing; CMakePresets.json generation is not applicable.'
        )
    }

    $presetPlan = Get-AgentCodeIntelPresetPlan `
        -RepositoryRoot $repositoryRoot `
        -IsCMakeProject:$RepositoryDoctor.Shape.HasCMakeLists `
        -RequiresVcpkg:$RepositoryDoctor.Shape.HasVcpkgManifest

    return @(
        New-AgentRepoPlanStep `
            -Id 'cmake-presets' `
            -Status $presetPlan.Status `
            -Target $presetPlan.Target `
            -Detail $presetPlan.Detail `
            -Command $presetPlan.Command
    )
}

function Get-AgentRepoPlanStepById {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object[]] $Plan,

        [Parameter(Mandatory = $true)]
        [string] $Id
    )

    return @($Plan | Where-Object { $_.Id -eq $Id } | Select-Object -First 1)
}

function New-AgentRepoWorkflowStep {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [int] $Order,

        [Parameter(Mandatory = $true)]
        [string] $Id,

        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [ValidateSet('done', 'next', 'ready', 'blocked', 'optional')]
        [string] $Status,

        [Parameter()]
        [AllowEmptyString()]
        [string] $Command = '',

        [Parameter()]
        [AllowEmptyString()]
        [string] $Target = '',

        [Parameter()]
        [AllowEmptyString()]
        [string] $Detail = '',

        [Parameter()]
        [AllowEmptyString()]
        [string] $PlanStatus = ''
    )

    return [pscustomobject]@{
        Order = $Order
        Id = $Id
        Name = $Name
        Status = $Status
        Command = $Command
        Target = $Target
        Detail = $Detail
        PlanStatus = $PlanStatus
    }
}

function New-AgentRepoWorkflowCandidate {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [int] $Order,

        [Parameter(Mandatory = $true)]
        [string] $Id,

        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [ValidateSet('done', 'actionable', 'blocked', 'optional')]
        [string] $State,

        [Parameter()]
        [AllowEmptyString()]
        [string] $Command = '',

        [Parameter()]
        [AllowEmptyString()]
        [string] $Target = '',

        [Parameter()]
        [AllowEmptyString()]
        [string] $Detail = '',

        [Parameter()]
        [AllowEmptyString()]
        [string] $PlanStatus = ''
    )

    return [pscustomobject]@{
        Order = $Order
        Id = $Id
        Name = $Name
        State = $State
        Command = $Command
        Target = $Target
        Detail = $Detail
        PlanStatus = $PlanStatus
    }
}

function Convert-AgentRepoPlanStepToWorkflowCandidate {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [int] $Order,

        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [object] $Step,

        [Parameter(Mandatory = $true)]
        [string] $Command,

        [Parameter()]
        [switch] $Optional
    )

    $state = switch ($Step.Status) {
        'skipped' { 'done' }
        'blocked' { 'blocked' }
        default { if ($Optional) { 'optional' } else { 'actionable' } }
    }

    $detail = if ($Optional -and $state -eq 'optional') {
        "$($Step.Detail) Optional because no tests directory was detected."
    }
    else {
        $Step.Detail
    }

    return New-AgentRepoWorkflowCandidate `
        -Order $Order `
        -Id $Step.Id `
        -Name $Name `
        -State $state `
        -Command $(if ($state -eq 'done') { '' } else { $Command }) `
        -Target $Step.Target `
        -Detail $detail `
        -PlanStatus $Step.Status
}

function Convert-AgentRepoWorkflowCandidateToStep {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Candidate,

        [Parameter(Mandatory = $true)]
        [ref] $NextAssigned
    )

    $status = switch ($Candidate.State) {
        'actionable' {
            if (-not $NextAssigned.Value) {
                $NextAssigned.Value = $true
                'next'
            }
            else {
                'ready'
            }
        }
        default { $Candidate.State }
    }

    return New-AgentRepoWorkflowStep `
        -Order $Candidate.Order `
        -Id $Candidate.Id `
        -Name $Candidate.Name `
        -Status $status `
        -Command $Candidate.Command `
        -Target $Candidate.Target `
        -Detail $Candidate.Detail `
        -PlanStatus $Candidate.PlanStatus
}

function New-AgentRepoWorkflowCommand {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot,

        [Parameter(Mandatory = $true)]
        [string] $Command
    )

    return "agent-repo $Command -Path `"$RepositoryRoot`""
}

function Get-AgentRepoWorkflowPlanStep {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object[]] $Plan,

        [Parameter(Mandatory = $true)]
        [string] $Id
    )

    $step = Get-AgentRepoPlanStepById -Plan $Plan -Id $Id

    if ($step.Count -gt 0) {
        return $step[0]
    }

    return [pscustomobject]@{
        Id = $Id
        Status = 'blocked'
        Target = ''
        Detail = "Plan step '$Id' was not produced."
        Command = ''
    }
}

function Get-AgentRepoWorkflow {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $RepositoryDoctor,

        [Parameter(Mandatory = $true)]
        [object] $HostSummary
    )

    $repositoryRoot = $RepositoryDoctor.RepositoryRoot
    $candidates = New-Object System.Collections.Generic.List[object]

    $candidates.Add((New-AgentRepoWorkflowCandidate `
        -Order 1 `
        -Id 'host-tools' `
        -Name 'Host tools' `
        -State $(if ($HostSummary.Ready) { 'done' } else { 'actionable' }) `
        -Command 'scripts/agents/agent-tools.ps1 doctor -OfferInstall' `
        -Target $repositoryRoot `
        -Detail $HostSummary.Summary.Detail `
        -PlanStatus $HostSummary.Summary.Status))

    $candidates.Add((New-AgentRepoWorkflowCandidate `
        -Order 2 `
        -Id 'repository-doctor' `
        -Name 'Repository doctor' `
        -State 'done' `
        -Command '' `
        -Target $repositoryRoot `
        -Detail 'Repository snapshot resolved.' `
        -PlanStatus 'pass'))

    $ensurePresetsPlan = @(Get-AgentRepoEnsurePresetsPlan -RepositoryDoctor $RepositoryDoctor)
    $candidates.Add((Convert-AgentRepoPlanStepToWorkflowCandidate `
        -Order 3 `
        -Name 'Ensure CMake presets' `
        -Step (Get-AgentRepoWorkflowPlanStep -Plan $ensurePresetsPlan -Id 'cmake-presets') `
        -Command (New-AgentRepoWorkflowCommand -RepositoryRoot $repositoryRoot -Command 'ensure-presets')))

    $configurePlan = @(Get-AgentRepoConfigurePlan -RepositoryDoctor $RepositoryDoctor -HostSummary $HostSummary)
    $candidates.Add((Convert-AgentRepoPlanStepToWorkflowCandidate `
        -Order 4 `
        -Name 'Configure code-intel tree' `
        -Step (Get-AgentRepoWorkflowPlanStep -Plan $configurePlan -Id 'cmake-configure') `
        -Command (New-AgentRepoWorkflowCommand -RepositoryRoot $repositoryRoot -Command 'configure')))

    $publishPlan = @(Get-AgentRepoPublishCompileCommandsPlan -RepositoryDoctor $RepositoryDoctor)
    $candidates.Add((Convert-AgentRepoPlanStepToWorkflowCandidate `
        -Order 5 `
        -Name 'Publish compile commands' `
        -Step (Get-AgentRepoWorkflowPlanStep -Plan $publishPlan -Id 'publish-compile-commands') `
        -Command (New-AgentRepoWorkflowCommand -RepositoryRoot $repositoryRoot -Command 'publish-compile-commands')))

    $buildPlan = @(Get-AgentRepoBuildPlan -RepositoryDoctor $RepositoryDoctor -HostSummary $HostSummary)
    $candidates.Add((Convert-AgentRepoPlanStepToWorkflowCandidate `
        -Order 6 `
        -Name 'Build code-intel preset' `
        -Step (Get-AgentRepoWorkflowPlanStep -Plan $buildPlan -Id 'cmake-build') `
        -Command (New-AgentRepoWorkflowCommand -RepositoryRoot $repositoryRoot -Command 'build')))

    $testPlan = @(Get-AgentRepoTestPlan -RepositoryDoctor $RepositoryDoctor -HostSummary $HostSummary)
    $candidates.Add((Convert-AgentRepoPlanStepToWorkflowCandidate `
        -Order 7 `
        -Name 'Run CTest preset' `
        -Step (Get-AgentRepoWorkflowPlanStep -Plan $testPlan -Id 'cmake-test') `
        -Command (New-AgentRepoWorkflowCommand -RepositoryRoot $repositoryRoot -Command 'test') `
        -Optional:(-not $RepositoryDoctor.Shape.HasTestsDirectory)))

    $serenaPlan = @(Get-AgentRepoSerenaIndexPlan -RepositoryDoctor $RepositoryDoctor -HostSummary $HostSummary)
    $candidates.Add((Convert-AgentRepoPlanStepToWorkflowCandidate `
        -Order 8 `
        -Name 'Index Serena project' `
        -Step (Get-AgentRepoWorkflowPlanStep -Plan $serenaPlan -Id 'serena-project') `
        -Command (New-AgentRepoWorkflowCommand -RepositoryRoot $repositoryRoot -Command 'serena-index')))

    $graphifyPlan = @(Get-AgentRepoGraphifyUpdatePlan -RepositoryDoctor $RepositoryDoctor)
    $candidates.Add((Convert-AgentRepoPlanStepToWorkflowCandidate `
        -Order 9 `
        -Name 'Update Graphify graph' `
        -Step (Get-AgentRepoWorkflowPlanStep -Plan $graphifyPlan -Id 'graphify-graph') `
        -Command (New-AgentRepoWorkflowCommand -RepositoryRoot $repositoryRoot -Command 'graphify-update')))

    $agentsMdPlan = @(Get-AgentRepoEnsureAgentsMdPlan -RepositoryDoctor $RepositoryDoctor)
    $candidates.Add((Convert-AgentRepoPlanStepToWorkflowCandidate `
        -Order 10 `
        -Name 'Ensure AGENTS.md guidance' `
        -Step (Get-AgentRepoWorkflowPlanStep -Plan $agentsMdPlan -Id 'agents-md') `
        -Command (New-AgentRepoWorkflowCommand -RepositoryRoot $repositoryRoot -Command 'ensure-agents-md')))

    $nextAssigned = $false
    $steps = @(
        foreach ($candidate in @($candidates.ToArray())) {
            Convert-AgentRepoWorkflowCandidateToStep -Candidate $candidate -NextAssigned ([ref] $nextAssigned)
        }
    )
    $nextStep = @($steps | Where-Object { $_.Status -eq 'next' } | Select-Object -First 1)

    return [pscustomobject]@{
        RepositoryRoot = $repositoryRoot
        Steps = $steps
        NextCommand = if ($nextStep.Count -gt 0) { $nextStep[0].Command } else { '' }
        Complete = $nextStep.Count -eq 0 -and @($steps | Where-Object { $_.Status -eq 'blocked' }).Count -eq 0
    }
}

function Invoke-AgentRepoEnsurePresetsPlan {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [object] $RepositoryDoctor,

        [Parameter(Mandatory = $true)]
        [object[]] $Plan
    )

    $results = New-Object System.Collections.Generic.List[object]
    $cmakePresetsStep = Get-AgentRepoPlanStepById -Plan $Plan -Id 'cmake-presets'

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

function Get-AgentRepoHostToolBlocker {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object[]] $HostResults,

        [Parameter(Mandatory = $true)]
        [string[]] $RequiredId
    )

    return @(
        foreach ($id in $RequiredId) {
            $result = @($HostResults | Where-Object { $_.Id -eq $id } | Select-Object -First 1)

            if ($result.Count -eq 0) {
                [pscustomobject]@{
                    Id = $id
                    Status = 'missing'
                    Detail = 'Tool check result is missing.'
                }
                continue
            }

            if ($result[0].Status -ne 'found') {
                [pscustomobject]@{
                    Id = $result[0].Id
                    Status = $result[0].Status
                    Detail = $result[0].Detail
                }
            }
        }
    )
}

function Get-AgentRepoConfigureHostBlocker {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object[]] $HostResults,

        [Parameter()]
        [bool] $RequiresVcpkg = $false
    )

    $requiredIds = @('cmake', 'ninja', 'msvc-devshell')

    if ($RequiresVcpkg) {
        $requiredIds += 'vcpkg'
    }

    return @(
        Get-AgentRepoHostToolBlocker `
            -HostResults $HostResults `
            -RequiredId $requiredIds
    )
}

function Get-AgentRepoConfigurePlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $RepositoryDoctor,

        [Parameter(Mandatory = $true)]
        [object] $HostSummary
    )

    $repositoryRoot = $RepositoryDoctor.RepositoryRoot

    if (-not $RepositoryDoctor.Shape.HasCMakeLists) {
        return @(
            New-AgentRepoPlanStep `
                -Id 'cmake-configure' `
                -Status 'blocked' `
                -Target $repositoryRoot `
                -Detail 'CMakeLists.txt is missing; CMake configure is not applicable.'
        )
    }

    $presetReady = Test-AgentCodeIntelConfigurePresetReady `
        -RepositoryRoot $repositoryRoot `
        -RequiresVcpkg:$RepositoryDoctor.Shape.HasVcpkgManifest

    if (-not $presetReady.Ready) {
        return @(
            New-AgentRepoPlanStep `
                -Id 'cmake-configure' `
                -Status 'blocked' `
                -Target $presetReady.Target `
                -Detail $presetReady.Detail `
                -Command 'agent-repo ensure-presets -Path <repo>'
        )
    }

    $hostBlockers = @(Get-AgentRepoConfigureHostBlocker `
        -HostResults $HostSummary.Results `
        -RequiresVcpkg:$RepositoryDoctor.Shape.HasVcpkgManifest)

    if ($hostBlockers.Count -gt 0) {
        $blockingDetail = @(
            $hostBlockers |
                ForEach-Object { '{0}={1}' -f $_.Id, $_.Status }
        ) -join ', '

        return @(
            New-AgentRepoPlanStep `
                -Id 'cmake-configure' `
                -Status 'blocked' `
                -Target $repositoryRoot `
                -Detail "Blocking configure tool checks: $blockingDetail." `
                -Command 'scripts/agents/agent-tools.ps1 doctor -OfferInstall'
        )
    }

    return @(
        New-AgentRepoPlanStep `
            -Id 'cmake-configure' `
            -Status 'would-run' `
            -Target (Join-Path $repositoryRoot 'build\code-intel') `
            -Detail 'Would run CMake configure with the code-intel preset and then verify generated compile_commands.json.' `
            -Command 'cmake --preset code-intel'
    )
}

function Invoke-AgentRepoConfigurePlan {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [object] $RepositoryDoctor,

        [Parameter(Mandatory = $true)]
        [object[]] $Plan
    )

    $step = Get-AgentRepoPlanStepById -Plan $Plan -Id 'cmake-configure'

    if ($step.Count -eq 0) {
        return @()
    }

    if ($step[0].Status -ne 'would-run') {
        return @(
            [pscustomobject]@{
                Id = 'cmake-configure'
                Status = 'blocked'
                Target = $step[0].Target
                Detail = $step[0].Detail
                Command = $step[0].Command
                CompileCommandsPath = Join-Path $RepositoryDoctor.RepositoryRoot 'build\code-intel\compile_commands.json'
                CompileCommandsStatus = 'not-checked'
            }
        )
    }

    return @(
        Invoke-AgentCMakeConfigureCodeIntel `
            -RepositoryRoot $RepositoryDoctor.RepositoryRoot `
            -WhatIf:$WhatIfPreference
    )
}

function Get-AgentRepoBuildPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $RepositoryDoctor,

        [Parameter(Mandatory = $true)]
        [object] $HostSummary
    )

    $repositoryRoot = $RepositoryDoctor.RepositoryRoot

    if (-not $RepositoryDoctor.Shape.HasCMakeLists) {
        return @(
            New-AgentRepoPlanStep `
                -Id 'cmake-build' `
                -Status 'blocked' `
                -Target $repositoryRoot `
                -Detail 'CMakeLists.txt is missing; CMake build is not applicable.'
        )
    }

    $buildPresetReady = Test-AgentCodeIntelBuildPresetReady `
        -RepositoryRoot $repositoryRoot `
        -RequiresVcpkg:$RepositoryDoctor.Shape.HasVcpkgManifest

    if (-not $buildPresetReady.Ready) {
        return @(
            New-AgentRepoPlanStep `
                -Id 'cmake-build' `
                -Status 'blocked' `
                -Target $buildPresetReady.Target `
                -Detail $buildPresetReady.Detail `
                -Command 'agent-repo ensure-presets -Path <repo>'
        )
    }

    $generatedDatabase = Test-AgentGeneratedCompileCommands -RepositoryRoot $repositoryRoot

    if (-not $generatedDatabase.Ready) {
        return @(
            New-AgentRepoPlanStep `
                -Id 'cmake-build' `
                -Status 'blocked' `
                -Target $generatedDatabase.Path `
                -Detail "The code-intel build tree is not configured: $($generatedDatabase.Detail)" `
                -Command 'agent-repo configure -Path <repo>'
        )
    }

    $hostBlockers = @(
        Get-AgentRepoHostToolBlocker `
            -HostResults $HostSummary.Results `
            -RequiredId @('cmake', 'ninja', 'msvc-devshell')
    )

    if ($hostBlockers.Count -gt 0) {
        $blockingDetail = @(
            $hostBlockers |
                ForEach-Object { '{0}={1}' -f $_.Id, $_.Status }
        ) -join ', '

        return @(
            New-AgentRepoPlanStep `
                -Id 'cmake-build' `
                -Status 'blocked' `
                -Target $repositoryRoot `
                -Detail "Blocking build tool checks: $blockingDetail." `
                -Command 'scripts/agents/agent-tools.ps1 doctor -OfferInstall'
        )
    }

    return @(
        New-AgentRepoPlanStep `
            -Id 'cmake-build' `
            -Status 'would-run' `
            -Target (Join-Path $repositoryRoot 'build\code-intel') `
            -Detail 'Would run CMake build with the code-intel preset.' `
            -Command 'cmake --build --preset code-intel'
    )
}

function Invoke-AgentRepoBuildPlan {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [object] $RepositoryDoctor,

        [Parameter(Mandatory = $true)]
        [object[]] $Plan
    )

    $step = Get-AgentRepoPlanStepById -Plan $Plan -Id 'cmake-build'

    if ($step.Count -eq 0) {
        return @()
    }

    if ($step[0].Status -ne 'would-run') {
        return @(
            [pscustomobject]@{
                Id = 'cmake-build'
                Status = 'blocked'
                Target = $step[0].Target
                Detail = $step[0].Detail
                Command = $step[0].Command
                ExitCode = $null
            }
        )
    }

    return @(
        Invoke-AgentCMakeBuildCodeIntel `
            -RepositoryRoot $RepositoryDoctor.RepositoryRoot `
            -WhatIf:$WhatIfPreference
    )
}

function Get-AgentRepoTestPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $RepositoryDoctor,

        [Parameter(Mandatory = $true)]
        [object] $HostSummary
    )

    $repositoryRoot = $RepositoryDoctor.RepositoryRoot

    if (-not $RepositoryDoctor.Shape.HasCMakeLists) {
        return @(
            New-AgentRepoPlanStep `
                -Id 'cmake-test' `
                -Status 'blocked' `
                -Target $repositoryRoot `
                -Detail 'CMakeLists.txt is missing; CTest is not applicable.'
        )
    }

    $testPresetReady = Test-AgentCodeIntelTestPresetReady `
        -RepositoryRoot $repositoryRoot `
        -RequiresVcpkg:$RepositoryDoctor.Shape.HasVcpkgManifest

    if (-not $testPresetReady.Ready) {
        return @(
            New-AgentRepoPlanStep `
                -Id 'cmake-test' `
                -Status 'blocked' `
                -Target $testPresetReady.Target `
                -Detail $testPresetReady.Detail `
                -Command 'agent-repo ensure-presets -Path <repo>'
        )
    }

    $generatedDatabase = Test-AgentGeneratedCompileCommands -RepositoryRoot $repositoryRoot

    if (-not $generatedDatabase.Ready) {
        return @(
            New-AgentRepoPlanStep `
                -Id 'cmake-test' `
                -Status 'blocked' `
                -Target $generatedDatabase.Path `
                -Detail "The code-intel build tree is not configured: $($generatedDatabase.Detail)" `
                -Command 'agent-repo configure -Path <repo>'
        )
    }

    $ctestReady = Test-AgentCTestCommandReady

    if (-not $ctestReady.Ready) {
        return @(
            New-AgentRepoPlanStep `
                -Id 'cmake-test' `
                -Status 'blocked' `
                -Target $repositoryRoot `
                -Detail $ctestReady.Detail `
                -Command 'scripts/agents/agent-tools.ps1 doctor -OfferInstall'
        )
    }

    $hostBlockers = @(
        Get-AgentRepoHostToolBlocker `
            -HostResults $HostSummary.Results `
            -RequiredId @('msvc-devshell')
    )

    if ($hostBlockers.Count -gt 0) {
        $blockingDetail = @(
            $hostBlockers |
                ForEach-Object { '{0}={1}' -f $_.Id, $_.Status }
        ) -join ', '

        return @(
            New-AgentRepoPlanStep `
                -Id 'cmake-test' `
                -Status 'blocked' `
                -Target $repositoryRoot `
                -Detail "Blocking test tool checks: $blockingDetail." `
                -Command 'scripts/agents/agent-tools.ps1 doctor -OfferInstall'
        )
    }

    return @(
        New-AgentRepoPlanStep `
            -Id 'cmake-test' `
            -Status 'would-run' `
            -Target (Join-Path $repositoryRoot 'build\code-intel') `
            -Detail 'Would run CTest with the code-intel preset. This does not build targets first.' `
            -Command 'ctest --preset code-intel'
    )
}

function Invoke-AgentRepoTestPlan {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [object] $RepositoryDoctor,

        [Parameter(Mandatory = $true)]
        [object[]] $Plan
    )

    $step = Get-AgentRepoPlanStepById -Plan $Plan -Id 'cmake-test'

    if ($step.Count -eq 0) {
        return @()
    }

    if ($step[0].Status -ne 'would-run') {
        return @(
            [pscustomobject]@{
                Id = 'cmake-test'
                Status = 'blocked'
                Target = $step[0].Target
                Detail = $step[0].Detail
                Command = $step[0].Command
                ExitCode = $null
            }
        )
    }

    return @(
        Invoke-AgentCMakeTestCodeIntel `
            -RepositoryRoot $RepositoryDoctor.RepositoryRoot `
            -WhatIf:$WhatIfPreference
    )
}

function Get-AgentRepoSerenaIndexPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $RepositoryDoctor,

        [Parameter(Mandatory = $true)]
        [object] $HostSummary
    )

    $repositoryRoot = $RepositoryDoctor.RepositoryRoot
    $target = Join-Path $repositoryRoot '.serena\project.yml'

    if (-not $RepositoryDoctor.Shape.HasCMakeLists) {
        return @(
            New-AgentRepoPlanStep `
                -Id 'serena-project' `
                -Status 'blocked' `
                -Target $target `
                -Detail 'CMakeLists.txt is missing; Serena C++ indexing is not applicable.'
        )
    }

    $rootDatabase = Test-AgentCompileCommandsFile -Path (Join-Path $repositoryRoot 'compile_commands.json')

    if (-not $rootDatabase.Ready) {
        return @(
            New-AgentRepoPlanStep `
                -Id 'serena-project' `
                -Status 'blocked' `
                -Target $rootDatabase.Path `
                -Detail "Repository root compile_commands.json is not ready: $($rootDatabase.Detail)" `
                -Command 'agent-repo publish-compile-commands -Path <repo>'
        )
    }

    $hostBlockers = @(
        Get-AgentRepoHostToolBlocker `
            -HostResults $HostSummary.Results `
            -RequiredId @('serena')
    )

    if ($hostBlockers.Count -gt 0) {
        $blockingDetail = @(
            $hostBlockers |
                ForEach-Object { '{0}={1}' -f $_.Id, $_.Status }
        ) -join ', '

        return @(
            New-AgentRepoPlanStep `
                -Id 'serena-project' `
                -Status 'blocked' `
                -Target $repositoryRoot `
                -Detail "Blocking Serena tool checks: $blockingDetail." `
                -Command 'scripts/agents/agent-tools.ps1 doctor -OfferInstall'
        )
    }

    $state = Get-AgentSerenaProjectState -RepositoryRoot $repositoryRoot
    $status = if ($state.ProjectFileExists) { 'would-run' } else { 'would-create' }
    $command = if ($state.ProjectFileExists) { 'serena project index' } else { 'serena project create --index' }
    $detail = if ($state.ProjectFileExists) {
        "Would update the existing Serena project index using root compile_commands.json; entries=$($rootDatabase.Count)."
    }
    else {
        "Would create the Serena project and index it using root compile_commands.json; entries=$($rootDatabase.Count)."
    }

    return @(
        New-AgentRepoPlanStep `
            -Id 'serena-project' `
            -Status $status `
            -Target $state.ProjectFile `
            -Detail $detail `
            -Command $command
    )
}

function Invoke-AgentRepoSerenaIndexPlan {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [object] $RepositoryDoctor,

        [Parameter(Mandatory = $true)]
        [object[]] $Plan
    )

    $step = Get-AgentRepoPlanStepById -Plan $Plan -Id 'serena-project'

    if ($step.Count -eq 0) {
        return @()
    }

    switch ($step[0].Status) {
        'would-create' {
            return @(
                Invoke-AgentSerenaProjectIndex `
                    -RepositoryRoot $RepositoryDoctor.RepositoryRoot `
                    -Mode 'create-index' `
                    -WhatIf:$WhatIfPreference
            )
        }

        'would-run' {
            return @(
                Invoke-AgentSerenaProjectIndex `
                    -RepositoryRoot $RepositoryDoctor.RepositoryRoot `
                    -Mode 'index' `
                    -WhatIf:$WhatIfPreference
            )
        }

        default {
            return @(
                [pscustomobject]@{
                    Id = 'serena-project'
                    Status = 'blocked'
                    Target = $step[0].Target
                    Detail = $step[0].Detail
                    Command = $step[0].Command
                    ProjectStatus = 'not-checked'
                    ExitCode = $null
                }
            )
        }
    }
}

function Get-AgentRepoGraphifyUpdatePlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $RepositoryDoctor
    )

    $repositoryRoot = $RepositoryDoctor.RepositoryRoot
    $graphify = Test-AgentGraphifyCommandReady
    $state = Get-AgentGraphifyState -RepositoryRoot $repositoryRoot

    if (-not $graphify.Ready) {
        return @(
            New-AgentRepoPlanStep `
                -Id 'graphify-graph' `
                -Status 'blocked' `
                -Target $state.GraphFile `
                -Detail $graphify.Detail `
                -Command 'scripts/agents/agent-tools.ps1 doctor'
        )
    }

    if ($state.GraphExists) {
        return @(
            New-AgentRepoPlanStep `
                -Id 'graphify-graph' `
                -Status 'would-run' `
                -Target $state.GraphFile `
                -Detail 'Would update the existing Graphify graph using graphify update.' `
                -Command 'graphify update .'
        )
    }

    return @(
        New-AgentRepoPlanStep `
            -Id 'graphify-graph' `
            -Status 'would-create' `
            -Target $state.GraphFile `
            -Detail 'Would create a code-only Graphify graph for this repository.' `
            -Command 'graphify extract . --code-only'
    )
}

function Invoke-AgentRepoGraphifyUpdatePlan {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [object] $RepositoryDoctor,

        [Parameter(Mandatory = $true)]
        [object[]] $Plan
    )

    $step = Get-AgentRepoPlanStepById -Plan $Plan -Id 'graphify-graph'

    if ($step.Count -eq 0) {
        return @()
    }

    switch ($step[0].Status) {
        'would-create' {
            return @(
                Invoke-AgentGraphifyUpdate `
                    -RepositoryRoot $RepositoryDoctor.RepositoryRoot `
                    -Mode 'create' `
                    -WhatIf:$WhatIfPreference
            )
        }

        'would-run' {
            return @(
                Invoke-AgentGraphifyUpdate `
                    -RepositoryRoot $RepositoryDoctor.RepositoryRoot `
                    -Mode 'update' `
                    -WhatIf:$WhatIfPreference
            )
        }

        default {
            return @(
                [pscustomobject]@{
                    Id = 'graphify-graph'
                    Status = 'blocked'
                    Target = $step[0].Target
                    Detail = $step[0].Detail
                    Command = $step[0].Command
                    GraphStatus = 'not-checked'
                    ReportStatus = 'not-checked'
                    ExitCode = $null
                }
            )
        }
    }
}

function Get-AgentRepoEnsureAgentsMdPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $RepositoryDoctor
    )

    $repositoryRoot = $RepositoryDoctor.RepositoryRoot
    $state = Get-AgentGuidanceState -RepositoryRoot $repositoryRoot

    if (-not $RepositoryDoctor.Shape.HasCMakeLists) {
        return @(
            New-AgentRepoPlanStep `
                -Id 'agents-md' `
                -Status 'blocked' `
                -Target $state.Path `
                -Detail 'CMakeLists.txt is missing; C++ agent guidance is not applicable.'
        )
    }

    if ($state.HasBrokenManagedBlock) {
        return @(
            New-AgentRepoPlanStep `
                -Id 'agents-md' `
                -Status 'blocked' `
                -Target $state.Path `
                -Detail $state.Detail
        )
    }

    if (-not $state.Exists) {
        return @(
            New-AgentRepoPlanStep `
                -Id 'agents-md' `
                -Status 'would-create' `
                -Target $state.Path `
                -Detail 'Would create AGENTS.md with concise C++ agent workflow guidance.' `
                -Command 'agent-repo ensure-agents-md -Path <repo>'
        )
    }

    if ($state.NeedsUpdate) {
        return @(
            New-AgentRepoPlanStep `
                -Id 'agents-md' `
                -Status 'would-merge' `
                -Target $state.Path `
                -Detail $state.Detail `
                -Command 'agent-repo ensure-agents-md -Path <repo>'
        )
    }

    return @(
        New-AgentRepoPlanStep `
            -Id 'agents-md' `
            -Status 'skipped' `
            -Target $state.Path `
            -Detail $state.Detail
    )
}

function Invoke-AgentRepoEnsureAgentsMdPlan {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [object] $RepositoryDoctor,

        [Parameter(Mandatory = $true)]
        [object[]] $Plan
    )

    $step = Get-AgentRepoPlanStepById -Plan $Plan -Id 'agents-md'

    if ($step.Count -eq 0) {
        return @()
    }

    switch ($step[0].Status) {
        'would-create' {
            return @(
                Set-AgentGuidanceFile `
                    -RepositoryRoot $RepositoryDoctor.RepositoryRoot `
                    -WhatIf:$WhatIfPreference
            )
        }

        'would-merge' {
            return @(
                Set-AgentGuidanceFile `
                    -RepositoryRoot $RepositoryDoctor.RepositoryRoot `
                    -WhatIf:$WhatIfPreference
            )
        }

        'skipped' {
            return @(
                [pscustomobject]@{
                    Id = 'agents-md'
                    Status = 'skipped'
                    Target = $step[0].Target
                    Detail = $step[0].Detail
                    BlockStatus = 'current'
                }
            )
        }

        default {
            return @(
                [pscustomobject]@{
                    Id = 'agents-md'
                    Status = 'blocked'
                    Target = $step[0].Target
                    Detail = $step[0].Detail
                    BlockStatus = 'not-checked'
                }
            )
        }
    }
}

function Get-AgentRepoPublishCompileCommandsPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $RepositoryDoctor
    )

    $repositoryRoot = $RepositoryDoctor.RepositoryRoot
    $target = Join-Path $repositoryRoot 'compile_commands.json'
    $commandLine = 'Copy-Item build\code-intel\compile_commands.json compile_commands.json -Force'

    if (-not $RepositoryDoctor.Shape.HasCMakeLists) {
        return @(
            New-AgentRepoPlanStep `
                -Id 'publish-compile-commands' `
                -Status 'blocked' `
                -Target $target `
                -Detail 'CMakeLists.txt is missing; compile_commands publishing is not applicable.'
        )
    }

    $state = Get-AgentCompileCommandsPublishState -RepositoryRoot $repositoryRoot

    if (-not $state.Generated.Ready) {
        return @(
            New-AgentRepoPlanStep `
                -Id 'publish-compile-commands' `
                -Status 'blocked' `
                -Target $target `
                -Detail "Generated compile_commands.json is not ready: $($state.Generated.Detail)" `
                -Command 'agent-repo configure -Path <repo>'
        )
    }

    if ($state.Root.Ready -and $state.SameContent) {
        return @(
            New-AgentRepoPlanStep `
                -Id 'publish-compile-commands' `
                -Status 'skipped' `
                -Target $target `
                -Detail "Repository root compile_commands.json is already up to date; entries=$($state.Root.Count)." `
                -Command ''
        )
    }

    $detail = if ($state.Root.Exists) {
        "Would replace repository root compile_commands.json with generated database; entries=$($state.Generated.Count)."
    }
    else {
        "Would copy generated compile_commands.json to repository root; entries=$($state.Generated.Count)."
    }

    return @(
        New-AgentRepoPlanStep `
            -Id 'publish-compile-commands' `
            -Status 'would-copy' `
            -Target $target `
            -Detail $detail `
            -Command $commandLine
    )
}

function Invoke-AgentRepoPublishCompileCommandsPlan {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [object] $RepositoryDoctor,

        [Parameter(Mandatory = $true)]
        [object[]] $Plan
    )

    $step = Get-AgentRepoPlanStepById -Plan $Plan -Id 'publish-compile-commands'

    if ($step.Count -eq 0) {
        return @()
    }

    switch ($step[0].Status) {
        'would-copy' {
            return @(
                Copy-AgentCompileCommandsToRoot `
                    -RepositoryRoot $RepositoryDoctor.RepositoryRoot `
                    -WhatIf:$WhatIfPreference
            )
        }

        'skipped' {
            $state = Get-AgentCompileCommandsPublishState -RepositoryRoot $RepositoryDoctor.RepositoryRoot

            return @(
                [pscustomobject]@{
                    Id = 'publish-compile-commands'
                    Status = 'skipped'
                    Target = $step[0].Target
                    Detail = $step[0].Detail
                    Command = $step[0].Command
                    Source = $state.Source
                    Entries = $state.Root.Count
                }
            )
        }

        default {
            return @(
                [pscustomobject]@{
                    Id = 'publish-compile-commands'
                    Status = 'blocked'
                    Target = $step[0].Target
                    Detail = $step[0].Detail
                    Command = $step[0].Command
                    Source = Join-Path $RepositoryDoctor.RepositoryRoot 'build\code-intel\compile_commands.json'
                    Entries = 0
                }
            )
        }
    }
}
