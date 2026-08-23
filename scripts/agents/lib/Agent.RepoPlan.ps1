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

function Get-AgentRepoIntegrationDoctorResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot
    )

    $items = @(
        [pscustomobject]@{
            Id = 'serena-project'
            Name = 'Serena project'
            Path = Join-Path $RepositoryRoot '.serena\project.yml'
            FoundDetail = '.serena/project.yml found.'
            MissingDetail = '.serena/project.yml is missing.'
            Recommendation = 'Run agent-repo serena-index after root compile_commands.json is ready.'
        }
        [pscustomobject]@{
            Id = 'serena-memories'
            Name = 'Serena memories'
            Path = Join-Path $RepositoryRoot '.serena\memories'
            FoundDetail = '.serena/memories found.'
            MissingDetail = '.serena/memories is missing.'
            Recommendation = 'Run onboarding after project indexing if durable memories are needed.'
        }
        [pscustomobject]@{
            Id = 'graphify-graph'
            Name = 'Graphify graph'
            Path = Join-Path $RepositoryRoot 'graphify-out\graph.json'
            FoundDetail = 'graphify-out/graph.json found.'
            MissingDetail = 'graphify-out/graph.json is missing.'
            Recommendation = 'Run agent-repo graphify-update to create a code graph.'
        }
        [pscustomobject]@{
            Id = 'graphify-report'
            Name = 'Graphify report'
            Path = Join-Path $RepositoryRoot 'graphify-out\GRAPH_REPORT.md'
            FoundDetail = 'graphify-out/GRAPH_REPORT.md found.'
            MissingDetail = 'graphify-out/GRAPH_REPORT.md is missing.'
            Recommendation = ''
        }
        [pscustomobject]@{
            Id = 'agents-md'
            Name = 'AGENTS.md'
            Path = Join-Path $RepositoryRoot 'AGENTS.md'
            FoundDetail = 'AGENTS.md found.'
            MissingDetail = 'AGENTS.md is missing.'
            Recommendation = 'Run agent-repo ensure-agents-md to add concise agent workflow guidance.'
        }
        [pscustomobject]@{
            Id = 'codex-dir'
            Name = '.codex'
            Path = Join-Path $RepositoryRoot '.codex'
            FoundDetail = '.codex directory found.'
            MissingDetail = '.codex directory is missing.'
            Recommendation = ''
        }
        [pscustomobject]@{
            Id = 'agents-dir'
            Name = '.agents'
            Path = Join-Path $RepositoryRoot '.agents'
            FoundDetail = '.agents directory found.'
            MissingDetail = '.agents directory is missing.'
            Recommendation = ''
        }
    )

    return @(
        foreach ($item in $items) {
            if ($item.Id -eq 'agents-md') {
                $state = Get-AgentGuidanceState -RepositoryRoot $RepositoryRoot
                $status = if (-not $state.Exists) {
                    'missing'
                }
                elseif ($state.HasBrokenManagedBlock -or $state.NeedsUpdate) {
                    'partial'
                }
                else {
                    'found'
                }

                New-AgentRepositoryDoctorResult `
                    -Id $item.Id `
                    -Name $item.Name `
                    -Status $status `
                    -Detail $state.Detail `
                    -Path $state.Path `
                    -Recommendation $(if ($status -eq 'found') { '' } else { $item.Recommendation })

                continue
            }

            $exists = Test-Path -LiteralPath $item.Path

            New-AgentRepositoryDoctorResult `
                -Id $item.Id `
                -Name $item.Name `
                -Status $(if ($exists) { 'found' } else { 'missing' }) `
                -Detail $(if ($exists) { $item.FoundDetail } else { $item.MissingDetail }) `
                -Path $item.Path `
                -Recommendation $(if ($exists) { '' } else { $item.Recommendation })
        }
    )
}

function Test-AgentRepoTestHostFixtureEnabled {
    [CmdletBinding()]
    param()

    return [string]::Equals($env:DOTFILES_AGENT_REPO_TEST_HOST_READY, '1', [System.StringComparison]::Ordinal)
}

function New-AgentRepoTestHostToolResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Id,

        [Parameter()]
        [bool] $Required = $true
    )

    return New-AgentToolResult `
        -Id $Id `
        -Name $Id `
        -Status 'found' `
        -Required $Required `
        -Source "test:$Id" `
        -Detail "$Id is available in the test fixture." `
        -InstallKind 'none'
}

function Get-AgentRepoTestHostSummaryResult {
    [CmdletBinding()]
    param()

    $hostResults = @(
        New-AgentRepoTestHostToolResult -Id 'git'
        New-AgentRepoTestHostToolResult -Id 'cmake'
        New-AgentRepoTestHostToolResult -Id 'ninja'
        New-AgentRepoTestHostToolResult -Id 'uv'
        New-AgentRepoTestHostToolResult -Id 'codex'
        New-AgentRepoTestHostToolResult -Id 'serena'
        New-AgentRepoTestHostToolResult -Id 'vcpkg'
        New-AgentRepoTestHostToolResult -Id 'msvc-devshell'
        New-AgentRepoTestHostToolResult -Id 'cl'
        New-AgentRepoTestHostToolResult -Id 'link'
        New-AgentRepoTestHostToolResult -Id 'graphify' -Required $false
    )

    return [pscustomobject]@{
        Ready = $true
        Results = $hostResults
        Summary = New-AgentRepositoryDoctorResult `
            -Id 'host-tools' `
            -Name 'Host tools' `
            -Status 'pass' `
            -Detail 'Required host tools are ready in the test fixture.' `
            -Recommendation ''
    }
}

function Get-AgentRepoHostSummaryResult {
    [CmdletBinding()]
    param()

    if (Test-AgentRepoTestHostFixtureEnabled) {
        return Get-AgentRepoTestHostSummaryResult
    }

    $hostResults = @(Get-AgentToolDoctorResult)
    $ready = Test-AgentToolDoctorPassed -Result $hostResults
    $blocking = @(
        $hostResults |
            Where-Object {
                $_.Required -and
                $_.Status -in @('missing', 'partial', 'available-not-active', 'missing-workload', 'blocked', 'manual', 'error')
            } |
            Where-Object {
                $_.Id -notin @('cl', 'link')
            }
    )

    return [pscustomobject]@{
        Ready = $ready
        Results = $hostResults
        Summary = New-AgentRepositoryDoctorResult `
            -Id 'host-tools' `
            -Name 'Host tools' `
            -Status $(if ($ready) { 'pass' } else { 'fail' }) `
            -Detail $(if ($ready) { 'Required host tools are ready.' } else { "Blocking host tool checks: $((@($blocking | Select-Object -ExpandProperty Id)) -join ', ')." }) `
            -Recommendation $(if ($ready) { '' } else { 'Run scripts/agents/agent-tools.ps1 doctor -OfferInstall first.' })
    }
}

function Get-AgentRepoNextStep {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $RepositoryDoctor,

        [Parameter(Mandatory = $true)]
        [object] $HostSummary,

        [Parameter(Mandatory = $true)]
        [object[]] $AllResults
    )

    $workflow = Get-AgentRepoWorkflow `
        -RepositoryDoctor $RepositoryDoctor `
        -HostSummary $HostSummary
    $status = Get-AgentRepoWorkflowStatus `
        -RepositoryDoctor $RepositoryDoctor `
        -HostSummary $HostSummary `
        -Workflow $workflow

    return Format-AgentRepoWorkflowStatusNextText -Status $status
}

function Get-AgentRepoDoctorSnapshot {
    [CmdletBinding()]
    param(
        [Parameter()]
        [string] $Path = '.'
    )

    $repositoryDoctor = Get-AgentRepositoryDoctorResult -Path $Path
    $hostSummary = Get-AgentRepoHostSummaryResult
    $results = New-Object System.Collections.Generic.List[object]

    $results.AddRange([object[]] $repositoryDoctor.Results)
    $results.Add($hostSummary.Summary)
    $results.AddRange([object[]] (Get-AgentCMakeCodeIntelDoctorResult -RepositoryRoot $repositoryDoctor.RepositoryRoot -IsCMakeProject:$repositoryDoctor.Shape.HasCMakeLists))
    $results.AddRange([object[]] (Get-AgentRepoIntegrationDoctorResult -RepositoryRoot $repositoryDoctor.RepositoryRoot))

    $allResults = @($results.ToArray())
    $workflow = Get-AgentRepoWorkflow `
        -RepositoryDoctor $repositoryDoctor `
        -HostSummary $hostSummary
    $workflowStatus = Get-AgentRepoWorkflowStatus `
        -RepositoryDoctor $repositoryDoctor `
        -HostSummary $hostSummary `
        -Workflow $workflow

    return [pscustomobject]@{
        RepositoryDoctor = $repositoryDoctor
        HostSummary = $hostSummary
        Results = $allResults
        Workflow = $workflow
        WorkflowStatus = $workflowStatus
        NextStep = Format-AgentRepoWorkflowStatusNextText -Status $workflowStatus
    }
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

function New-AgentRepoWorkflowStepSpec {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [int] $Order,

        [Parameter(Mandatory = $true)]
        [string] $Id,

        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter()]
        [AllowEmptyString()]
        [string] $CommandName = '',

        [Parameter()]
        [AllowEmptyString()]
        [string] $ExternalCommand = '',

        [Parameter(Mandatory = $true)]
        [ValidateSet('safe', 'explicit', 'manual')]
        [string] $AutoRunLevel,

        [Parameter()]
        [AllowEmptyString()]
        [string] $UntilAlias = '',

        [Parameter()]
        [bool] $OptionalWhenNoTests = $false
    )

    return [pscustomobject]@{
        Order = $Order
        Id = $Id
        Name = $Name
        CommandName = $CommandName
        ExternalCommand = $ExternalCommand
        AutoRunLevel = $AutoRunLevel
        UntilAlias = $UntilAlias
        OptionalWhenNoTests = $OptionalWhenNoTests
    }
}

function Get-AgentRepoWorkflowStepSpec {
    [CmdletBinding()]
    param()

    return @(
        New-AgentRepoWorkflowStepSpec `
            -Order 1 `
            -Id 'host-tools' `
            -Name 'Host tools' `
            -ExternalCommand 'scripts/agents/agent-tools.ps1 doctor -OfferInstall' `
            -AutoRunLevel 'manual'

        New-AgentRepoWorkflowStepSpec `
            -Order 2 `
            -Id 'repository-doctor' `
            -Name 'Repository doctor' `
            -AutoRunLevel 'safe'

        New-AgentRepoWorkflowStepSpec `
            -Order 3 `
            -Id 'cmake-presets' `
            -Name 'Ensure CMake presets' `
            -CommandName 'ensure-presets' `
            -AutoRunLevel 'safe' `
            -UntilAlias 'ensure-presets'

        New-AgentRepoWorkflowStepSpec `
            -Order 4 `
            -Id 'cmake-configure' `
            -Name 'Configure code-intel tree' `
            -CommandName 'configure' `
            -AutoRunLevel 'safe' `
            -UntilAlias 'configure'

        New-AgentRepoWorkflowStepSpec `
            -Order 5 `
            -Id 'publish-compile-commands' `
            -Name 'Publish compile commands' `
            -CommandName 'publish-compile-commands' `
            -AutoRunLevel 'safe' `
            -UntilAlias 'publish-compile-commands'

        New-AgentRepoWorkflowStepSpec `
            -Order 6 `
            -Id 'cmake-build' `
            -Name 'Build code-intel preset' `
            -CommandName 'build' `
            -AutoRunLevel 'explicit' `
            -UntilAlias 'build'

        New-AgentRepoWorkflowStepSpec `
            -Order 7 `
            -Id 'cmake-test' `
            -Name 'Run CTest preset' `
            -CommandName 'test' `
            -AutoRunLevel 'explicit' `
            -UntilAlias 'test' `
            -OptionalWhenNoTests $true

        New-AgentRepoWorkflowStepSpec `
            -Order 8 `
            -Id 'serena-project' `
            -Name 'Index Serena project' `
            -CommandName 'serena-index' `
            -AutoRunLevel 'manual'

        New-AgentRepoWorkflowStepSpec `
            -Order 9 `
            -Id 'graphify-graph' `
            -Name 'Update Graphify graph' `
            -CommandName 'graphify-update' `
            -AutoRunLevel 'manual'

        New-AgentRepoWorkflowStepSpec `
            -Order 10 `
            -Id 'agents-md' `
            -Name 'Ensure AGENTS.md guidance' `
            -CommandName 'ensure-agents-md' `
            -AutoRunLevel 'manual'
    )
}

function Get-AgentRepoWorkflowStepSpecById {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Id
    )

    return @(Get-AgentRepoWorkflowStepSpec | Where-Object { $_.Id -eq $Id } | Select-Object -First 1)
}

function Get-AgentRepoWorkflowStepSpecByUntilAlias {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $UntilAlias
    )

    return @(Get-AgentRepoWorkflowStepSpec | Where-Object { $_.UntilAlias -eq $UntilAlias } | Select-Object -First 1)
}

function Get-AgentRepoWorkflowStepCommand {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Spec,

        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot
    )

    if (-not [string]::IsNullOrWhiteSpace($Spec.ExternalCommand)) {
        return $Spec.ExternalCommand
    }

    if ([string]::IsNullOrWhiteSpace($Spec.CommandName)) {
        return ''
    }

    return New-AgentRepoWorkflowCommand -RepositoryRoot $RepositoryRoot -Command $Spec.CommandName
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
        [string] $PlanStatus = '',

        [Parameter()]
        [AllowEmptyString()]
        [string] $AutoRunLevel = '',

        [Parameter()]
        [AllowEmptyString()]
        [string] $UntilAlias = ''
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
        AutoRunLevel = $AutoRunLevel
        UntilAlias = $UntilAlias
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
        [string] $PlanStatus = '',

        [Parameter()]
        [AllowEmptyString()]
        [string] $AutoRunLevel = '',

        [Parameter()]
        [AllowEmptyString()]
        [string] $UntilAlias = ''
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
        AutoRunLevel = $AutoRunLevel
        UntilAlias = $UntilAlias
    }
}

function Convert-AgentRepoPlanStepToWorkflowCandidate {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Spec,

        [Parameter(Mandatory = $true)]
        [object] $Step,

        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot,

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
        -Order $Spec.Order `
        -Id $Step.Id `
        -Name $Spec.Name `
        -State $state `
        -Command $(if ($state -eq 'done') { '' } else { Get-AgentRepoWorkflowStepCommand -Spec $Spec -RepositoryRoot $RepositoryRoot }) `
        -Target $Step.Target `
        -Detail $detail `
        -PlanStatus $Step.Status `
        -AutoRunLevel $Spec.AutoRunLevel `
        -UntilAlias $Spec.UntilAlias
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
        -PlanStatus $Candidate.PlanStatus `
        -AutoRunLevel $Candidate.AutoRunLevel `
        -UntilAlias $Candidate.UntilAlias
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
    $specs = @{}

    foreach ($spec in Get-AgentRepoWorkflowStepSpec) {
        $specs[$spec.Id] = $spec
    }

    $hostToolsSpec = $specs['host-tools']
    $repositoryDoctorSpec = $specs['repository-doctor']

    $candidates.Add((New-AgentRepoWorkflowCandidate `
        -Order $hostToolsSpec.Order `
        -Id $hostToolsSpec.Id `
        -Name $hostToolsSpec.Name `
        -State $(if ($HostSummary.Ready) { 'done' } else { 'actionable' }) `
        -Command (Get-AgentRepoWorkflowStepCommand -Spec $hostToolsSpec -RepositoryRoot $repositoryRoot) `
        -Target $repositoryRoot `
        -Detail $HostSummary.Summary.Detail `
        -PlanStatus $HostSummary.Summary.Status `
        -AutoRunLevel $hostToolsSpec.AutoRunLevel `
        -UntilAlias $hostToolsSpec.UntilAlias))

    $candidates.Add((New-AgentRepoWorkflowCandidate `
        -Order $repositoryDoctorSpec.Order `
        -Id $repositoryDoctorSpec.Id `
        -Name $repositoryDoctorSpec.Name `
        -State 'done' `
        -Command (Get-AgentRepoWorkflowStepCommand -Spec $repositoryDoctorSpec -RepositoryRoot $repositoryRoot) `
        -Target $repositoryRoot `
        -Detail 'Repository snapshot resolved.' `
        -PlanStatus 'pass' `
        -AutoRunLevel $repositoryDoctorSpec.AutoRunLevel `
        -UntilAlias $repositoryDoctorSpec.UntilAlias))

    $ensurePresetsPlan = @(Get-AgentRepoEnsurePresetsPlan -RepositoryDoctor $RepositoryDoctor)
    $candidates.Add((Convert-AgentRepoPlanStepToWorkflowCandidate `
        -Spec $specs['cmake-presets'] `
        -Step (Get-AgentRepoWorkflowPlanStep -Plan $ensurePresetsPlan -Id 'cmake-presets') `
        -RepositoryRoot $repositoryRoot))

    $configurePlan = @(Get-AgentRepoConfigurePlan -RepositoryDoctor $RepositoryDoctor -HostSummary $HostSummary)
    $candidates.Add((Convert-AgentRepoPlanStepToWorkflowCandidate `
        -Spec $specs['cmake-configure'] `
        -Step (Get-AgentRepoWorkflowPlanStep -Plan $configurePlan -Id 'cmake-configure') `
        -RepositoryRoot $repositoryRoot))

    $publishPlan = @(Get-AgentRepoPublishCompileCommandsPlan -RepositoryDoctor $RepositoryDoctor)
    $candidates.Add((Convert-AgentRepoPlanStepToWorkflowCandidate `
        -Spec $specs['publish-compile-commands'] `
        -Step (Get-AgentRepoWorkflowPlanStep -Plan $publishPlan -Id 'publish-compile-commands') `
        -RepositoryRoot $repositoryRoot))

    $buildPlan = @(Get-AgentRepoBuildPlan -RepositoryDoctor $RepositoryDoctor -HostSummary $HostSummary)
    $candidates.Add((Convert-AgentRepoPlanStepToWorkflowCandidate `
        -Spec $specs['cmake-build'] `
        -Step (Get-AgentRepoWorkflowPlanStep -Plan $buildPlan -Id 'cmake-build') `
        -RepositoryRoot $repositoryRoot))

    $testPlan = @(Get-AgentRepoTestPlan -RepositoryDoctor $RepositoryDoctor -HostSummary $HostSummary)
    $testSpec = $specs['cmake-test']
    $candidates.Add((Convert-AgentRepoPlanStepToWorkflowCandidate `
        -Spec $testSpec `
        -Step (Get-AgentRepoWorkflowPlanStep -Plan $testPlan -Id 'cmake-test') `
        -RepositoryRoot $repositoryRoot `
        -Optional:($testSpec.OptionalWhenNoTests -and -not $RepositoryDoctor.Shape.HasTestsDirectory)))

    $serenaPlan = @(Get-AgentRepoSerenaIndexPlan -RepositoryDoctor $RepositoryDoctor -HostSummary $HostSummary)
    $candidates.Add((Convert-AgentRepoPlanStepToWorkflowCandidate `
        -Spec $specs['serena-project'] `
        -Step (Get-AgentRepoWorkflowPlanStep -Plan $serenaPlan -Id 'serena-project') `
        -RepositoryRoot $repositoryRoot))

    $graphifyPlan = @(Get-AgentRepoGraphifyUpdatePlan -RepositoryDoctor $RepositoryDoctor)
    $candidates.Add((Convert-AgentRepoPlanStepToWorkflowCandidate `
        -Spec $specs['graphify-graph'] `
        -Step (Get-AgentRepoWorkflowPlanStep -Plan $graphifyPlan -Id 'graphify-graph') `
        -RepositoryRoot $repositoryRoot))

    $agentsMdPlan = @(Get-AgentRepoEnsureAgentsMdPlan -RepositoryDoctor $RepositoryDoctor)
    $candidates.Add((Convert-AgentRepoPlanStepToWorkflowCandidate `
        -Spec $specs['agents-md'] `
        -Step (Get-AgentRepoWorkflowPlanStep -Plan $agentsMdPlan -Id 'agents-md') `
        -RepositoryRoot $repositoryRoot))

    $nextAssigned = $false
    $rawSteps = @(
        foreach ($candidate in @($candidates.ToArray())) {
            Convert-AgentRepoWorkflowCandidateToStep -Candidate $candidate -NextAssigned ([ref] $nextAssigned)
        }
    )
    $currentStepAssigned = $false
    $steps = @(
        foreach ($step in $rawSteps) {
            $status = $step.Status

            if ($step.Status -ne 'done') {
                if (-not $currentStepAssigned) {
                    $currentStepAssigned = $true
                }
                elseif ($step.Status -eq 'next') {
                    $status = 'ready'
                }
            }

            if ($status -eq $step.Status) {
                $step
                continue
            }

            New-AgentRepoWorkflowStep `
                -Order $step.Order `
                -Id $step.Id `
                -Name $step.Name `
                -Status $status `
                -Command $step.Command `
                -Target $step.Target `
                -Detail $step.Detail `
                -PlanStatus $step.PlanStatus `
                -AutoRunLevel $step.AutoRunLevel `
                -UntilAlias $step.UntilAlias
        }
    )
    $nextStep = @($steps | Where-Object { $_.Status -eq 'next' } | Select-Object -First 1)
    $currentStep = @($steps | Where-Object { $_.Status -ne 'done' } | Sort-Object Order | Select-Object -First 1)
    $blockedSteps = @($steps | Where-Object { $_.Status -eq 'blocked' })

    return [pscustomobject]@{
        RepositoryRoot = $repositoryRoot
        Steps = $steps
        CurrentStep = if ($currentStep.Count -gt 0) { $currentStep[0] } else { $null }
        NextStep = if ($nextStep.Count -gt 0) { $nextStep[0] } else { $null }
        NextCommand = if ($nextStep.Count -gt 0) { $nextStep[0].Command } else { '' }
        BlockedSteps = $blockedSteps
        Complete = $nextStep.Count -eq 0 -and $blockedSteps.Count -eq 0
    }
}

function Get-AgentRepoWorkflowStatus {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $RepositoryDoctor,

        [Parameter(Mandatory = $true)]
        [object] $HostSummary,

        [Parameter()]
        [AllowNull()]
        [object] $Workflow = $null
    )

    if ($null -eq $Workflow) {
        $Workflow = Get-AgentRepoWorkflow `
            -RepositoryDoctor $RepositoryDoctor `
            -HostSummary $HostSummary
    }

    $steps = @($Workflow.Steps)
    $currentStep = $Workflow.CurrentStep
    $nextStep = $Workflow.NextStep
    $blockedSteps = @($Workflow.BlockedSteps)
    $status = if ($Workflow.Complete) {
        'complete'
    }
    elseif ($null -ne $currentStep -and $currentStep.Status -eq 'blocked') {
        'blocked'
    }
    elseif ($null -ne $currentStep -and $currentStep.Status -eq 'optional') {
        'optional'
    }
    elseif ($null -ne $nextStep) {
        'actionable'
    }
    else {
        'idle'
    }

    $detail = switch ($status) {
        'complete' { 'Workflow has no required actionable step.' }
        'blocked' { "Current step '$($currentStep.Id)' is blocked: $($currentStep.Detail)" }
        'optional' { "Current step '$($currentStep.Id)' is optional: $($currentStep.Detail)" }
        'actionable' { "Current step '$($nextStep.Id)' is ready." }
        default { 'Workflow has no actionable next step.' }
    }

    return [pscustomobject]@{
        RepositoryRoot = $RepositoryDoctor.RepositoryRoot
        TargetPath = $RepositoryDoctor.TargetPath
        Status = $status
        Detail = $detail
        IsCMakeProject = [bool] $RepositoryDoctor.Shape.HasCMakeLists
        HasTestsDirectory = [bool] $RepositoryDoctor.Shape.HasTestsDirectory
        HostReady = [bool] $HostSummary.Ready
        Complete = [bool] $Workflow.Complete
        CurrentStep = $currentStep
        NextStep = $nextStep
        NextCommand = if ($null -ne $nextStep) { $nextStep.Command } else { '' }
        Counts = [pscustomobject]@{
            Total = $steps.Count
            Done = @($steps | Where-Object { $_.Status -eq 'done' }).Count
            Ready = @($steps | Where-Object { $_.Status -eq 'ready' }).Count
            Blocked = $blockedSteps.Count
            Optional = @($steps | Where-Object { $_.Status -eq 'optional' }).Count
            Pending = @($steps | Where-Object { $_.Status -ne 'done' }).Count
        }
        Steps = $steps
    }
}

function Format-AgentRepoWorkflowStatusNextText {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Status
    )

    $currentStep = $Status.CurrentStep
    $nextStep = $Status.NextStep

    if ($Status.Complete) {
        return 'Next step: none. Workflow has no required actionable step.'
    }

    if ($null -eq $currentStep) {
        return 'Next step: none. Workflow has no pending step.'
    }

    if ($currentStep.Status -eq 'blocked') {
        $command = if ([string]::IsNullOrWhiteSpace($currentStep.Command)) { '' } else { " Command: $($currentStep.Command)" }
        return "Next step blocked: $($currentStep.Name) [$($currentStep.Id)]. $($currentStep.Detail)$command"
    }

    if ($currentStep.Status -eq 'optional') {
        $command = if ([string]::IsNullOrWhiteSpace($currentStep.Command)) { '' } else { " Command: $($currentStep.Command)" }
        return "Next step optional: $($currentStep.Name) [$($currentStep.Id)]. $($currentStep.Detail)$command"
    }

    if ($null -ne $nextStep) {
        return "Next step: run $($nextStep.Command). $($nextStep.Detail)"
    }

    return "Next step: inspect $($currentStep.Name) [$($currentStep.Id)]. $($currentStep.Detail)"
}

function New-AgentRepoHandoffAction {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('run', 'install', 'manual', 'docs', 'verify')]
        [string] $Kind,

        [Parameter(Mandatory = $true)]
        [string] $Title,

        [Parameter()]
        [AllowEmptyString()]
        [string] $Command = '',

        [Parameter()]
        [AllowEmptyString()]
        [string] $Detail = '',

        [Parameter()]
        [AllowEmptyString()]
        [string] $ToolId = '',

        [Parameter()]
        [AllowEmptyString()]
        [string] $ToolStatus = '',

        [Parameter()]
        [AllowEmptyString()]
        [string] $PlanStatus = '',

        [Parameter()]
        [AllowEmptyString()]
        [string] $DocsUrl = '',

        [Parameter()]
        [AllowEmptyString()]
        [string] $DownloadUrl = ''
    )

    return [pscustomobject]@{
        Kind = $Kind
        Title = $Title
        Command = $Command
        Detail = $Detail
        ToolId = $ToolId
        ToolStatus = $ToolStatus
        PlanStatus = $PlanStatus
        DocsUrl = $DocsUrl
        DownloadUrl = $DownloadUrl
    }
}

function Get-AgentRepoToolHandoffCommand {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Tool
    )

    $suggestedCommands = @(Get-DotfilesObjectPropertyValue -Object $Tool -Name 'SuggestedCommands')

    if ($suggestedCommands.Count -gt 0 -and -not [string]::IsNullOrWhiteSpace([string] $suggestedCommands[0])) {
        return [string] $suggestedCommands[0]
    }

    $installCommand = @(Get-DotfilesObjectPropertyValue -Object $Tool -Name 'InstallCommand')

    if ($installCommand.Count -gt 0) {
        return Format-AgentCommandLine -Command @($installCommand)
    }

    $remediationCommand = Get-DotfilesObjectPropertyValue -Object $Tool -Name 'RemediationCommand'

    if (-not [string]::IsNullOrWhiteSpace([string] $remediationCommand)) {
        return [string] $remediationCommand
    }

    return ''
}

function Get-AgentRepoToolHandoffDetail {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Tool
    )

    $parts = New-Object System.Collections.Generic.List[string]

    foreach ($propertyName in @('Detail', 'ManualReason', 'InstallHint')) {
        $value = Get-DotfilesObjectPropertyValue -Object $Tool -Name $propertyName

        if (-not [string]::IsNullOrWhiteSpace([string] $value)) {
            $parts.Add([string] $value)
        }
    }

    return ($parts.ToArray() -join ' ')
}

function Get-AgentRepoBlockingHostTool {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object[]] $HostResults
    )

    return @(
        $HostResults |
            Where-Object {
                $_.Required -and
                $_.Status -in @('missing', 'partial', 'available-not-active', 'missing-workload', 'blocked', 'manual', 'error')
            } |
            Where-Object {
                $_.Id -notin @('cl', 'link')
            }
    )
}

function Get-AgentRepoHostToolsHandoffAction {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Step,

        [Parameter(Mandatory = $true)]
        [object] $HostSummary
    )

    $actions = New-Object System.Collections.Generic.List[object]

    if (-not [string]::IsNullOrWhiteSpace($Step.Command)) {
        $actions.Add((New-AgentRepoHandoffAction `
            -Kind 'run' `
            -Title 'Inspect host tools' `
            -Command $Step.Command `
            -Detail 'Run the host tool doctor to see installable tools, manual tools, and MSVC Developer Shell state.'))
    }

    foreach ($tool in Get-AgentRepoBlockingHostTool -HostResults @($HostSummary.Results)) {
        $command = Get-AgentRepoToolHandoffCommand -Tool $tool
        $kind = if ($tool.AutoInstallable) { 'install' } else { 'manual' }

        $actions.Add((New-AgentRepoHandoffAction `
            -Kind $kind `
            -Title "Resolve $($tool.Name)" `
            -Command $command `
            -Detail (Get-AgentRepoToolHandoffDetail -Tool $tool) `
            -ToolId $tool.Id `
            -ToolStatus $tool.Status `
            -DocsUrl $tool.DocsUrl `
            -DownloadUrl $tool.DownloadUrl))
    }

    return @($actions.ToArray())
}

function Get-AgentRepoHandoffToolMetadata {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $HostSummary,

        [Parameter(Mandatory = $true)]
        [string] $Id
    )

    $tool = @($HostSummary.Results | Where-Object { $_.Id -eq $Id } | Select-Object -First 1)

    if ($tool.Count -gt 0) {
        return $tool[0]
    }

    return $null
}

function Resolve-AgentRepoPlanHandoffCommand {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Step,

        [Parameter(Mandatory = $true)]
        [object] $PlanStep,

        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot
    )

    $command = if ($PlanStep.Status -eq 'blocked') {
        [string] $PlanStep.Command
    }
    else {
        [string] $Step.Command
    }

    if ([string]::IsNullOrWhiteSpace($command)) {
        $command = [string] $PlanStep.Command
    }

    if ([string]::IsNullOrWhiteSpace($command)) {
        return ''
    }

    return $command.Replace('<repo>', ('"' + $RepositoryRoot + '"'))
}

function Get-AgentRepoPlanHandoffKind {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Step,

        [Parameter(Mandatory = $true)]
        [object] $PlanStep,

        [Parameter()]
        [AllowEmptyString()]
        [string] $Command = ''
    )

    if ($PlanStep.Status -eq 'blocked') {
        if ([string]::IsNullOrWhiteSpace($Command)) {
            return 'manual'
        }

        return 'run'
    }

    if ($PlanStep.Status -eq 'skipped') {
        return 'verify'
    }

    if ($Step.AutoRunLevel -eq 'manual') {
        return 'manual'
    }

    return 'run'
}

function Get-AgentRepoPlanHandoffTitle {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $PlanStep,

        [Parameter(Mandatory = $true)]
        [string] $ActionName
    )

    switch ($PlanStep.Status) {
        'blocked' { return "Resolve $ActionName" }
        'skipped' { return "Verify $ActionName" }
        default { return "Run $ActionName" }
    }
}

function Get-AgentRepoPlanHandoffAction {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Step,

        [Parameter(Mandatory = $true)]
        [object] $PlanStep,

        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot,

        [Parameter(Mandatory = $true)]
        [string] $ActionName,

        [Parameter()]
        [AllowNull()]
        [object] $Tool = $null
    )

    $command = Resolve-AgentRepoPlanHandoffCommand -Step $Step -PlanStep $PlanStep -RepositoryRoot $RepositoryRoot
    $toolId = ''
    $toolStatus = ''
    $docsUrl = ''
    $downloadUrl = ''

    if ($null -ne $Tool) {
        $toolId = [string] (Get-DotfilesObjectPropertyValue -Object $Tool -Name 'Id')
        $toolStatus = [string] (Get-DotfilesObjectPropertyValue -Object $Tool -Name 'Status')
        $docsUrl = [string] (Get-DotfilesObjectPropertyValue -Object $Tool -Name 'DocsUrl')
        $downloadUrl = [string] (Get-DotfilesObjectPropertyValue -Object $Tool -Name 'DownloadUrl')
    }

    return @(
        New-AgentRepoHandoffAction `
            -Kind (Get-AgentRepoPlanHandoffKind -Step $Step -PlanStep $PlanStep -Command $command) `
            -Title (Get-AgentRepoPlanHandoffTitle -PlanStep $PlanStep -ActionName $ActionName) `
            -Command $command `
            -Detail $PlanStep.Detail `
            -ToolId $toolId `
            -ToolStatus $toolStatus `
            -PlanStatus $PlanStep.Status `
            -DocsUrl $docsUrl `
            -DownloadUrl $downloadUrl
    )
}

function Get-AgentRepoSerenaHandoffAction {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $RepositoryDoctor,

        [Parameter(Mandatory = $true)]
        [object] $HostSummary,

        [Parameter(Mandatory = $true)]
        [object] $Step
    )

    $plan = @(Get-AgentRepoSerenaIndexPlan -RepositoryDoctor $RepositoryDoctor -HostSummary $HostSummary)
    $planStep = Get-AgentRepoWorkflowPlanStep -Plan $plan -Id 'serena-project'
    $tool = Get-AgentRepoHandoffToolMetadata -HostSummary $HostSummary -Id 'serena'

    return Get-AgentRepoPlanHandoffAction `
        -Step $Step `
        -PlanStep $planStep `
        -RepositoryRoot $RepositoryDoctor.RepositoryRoot `
        -ActionName 'Serena indexing' `
        -Tool $tool
}

function Get-AgentRepoGraphifyHandoffAction {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $RepositoryDoctor,

        [Parameter(Mandatory = $true)]
        [object] $HostSummary,

        [Parameter(Mandatory = $true)]
        [object] $Step
    )

    $plan = @(Get-AgentRepoGraphifyUpdatePlan -RepositoryDoctor $RepositoryDoctor)
    $planStep = Get-AgentRepoWorkflowPlanStep -Plan $plan -Id 'graphify-graph'
    $tool = Get-AgentRepoHandoffToolMetadata -HostSummary $HostSummary -Id 'graphify'

    return Get-AgentRepoPlanHandoffAction `
        -Step $Step `
        -PlanStep $planStep `
        -RepositoryRoot $RepositoryDoctor.RepositoryRoot `
        -ActionName 'Graphify graph' `
        -Tool $tool
}

function Get-AgentRepoAgentsMdHandoffAction {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $RepositoryDoctor,

        [Parameter(Mandatory = $true)]
        [object] $Step
    )

    $plan = @(Get-AgentRepoEnsureAgentsMdPlan -RepositoryDoctor $RepositoryDoctor)
    $planStep = Get-AgentRepoWorkflowPlanStep -Plan $plan -Id 'agents-md'

    return Get-AgentRepoPlanHandoffAction `
        -Step $Step `
        -PlanStep $planStep `
        -RepositoryRoot $RepositoryDoctor.RepositoryRoot `
        -ActionName 'AGENTS.md guidance'
}

function Get-AgentRepoDefaultHandoffAction {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Step
    )

    if ([string]::IsNullOrWhiteSpace($Step.Command)) {
        return @()
    }

    $kind = if ($Step.AutoRunLevel -eq 'manual') { 'manual' } else { 'run' }
    $title = if ($Step.Status -eq 'blocked') { "Resolve $($Step.Name)" } else { "Run $($Step.Name)" }

    return @(
        New-AgentRepoHandoffAction `
            -Kind $kind `
            -Title $title `
            -Command $Step.Command `
            -Detail $Step.Detail `
            -PlanStatus $Step.PlanStatus
    )
}

function Get-AgentRepoWorkflowHandoff {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $RepositoryDoctor,

        [Parameter(Mandatory = $true)]
        [object] $HostSummary,

        [Parameter(Mandatory = $true)]
        [object] $WorkflowStatus
    )

    $currentStep = $WorkflowStatus.CurrentStep
    $actions = @()
    $summary = ''
    $handoffStatus = ''

    if ($WorkflowStatus.Complete) {
        $handoffStatus = 'complete'
        $summary = 'No handoff is needed; the workflow has no required actionable step.'
    }
    elseif ($null -eq $currentStep) {
        $handoffStatus = 'idle'
        $summary = 'No handoff is available because the workflow has no current step.'
    }
    else {
        $handoffStatus = if ($currentStep.AutoRunLevel -eq 'manual') {
            'manual'
        }
        elseif ($currentStep.Status -eq 'blocked') {
            'blocked'
        }
        elseif ($currentStep.Status -eq 'optional') {
            'optional'
        }
        else {
            'actionable'
        }

        $summary = switch ($handoffStatus) {
            'manual' { "Manual handoff required for '$($currentStep.Id)'." }
            'blocked' { "Workflow is blocked at '$($currentStep.Id)'." }
            'optional' { "Workflow is at optional step '$($currentStep.Id)'." }
            default { "Workflow step '$($currentStep.Id)' can be run from the terminal." }
        }

        $actions = switch ($currentStep.Id) {
            'host-tools' {
                Get-AgentRepoHostToolsHandoffAction -Step $currentStep -HostSummary $HostSummary
            }
            'serena-project' {
                Get-AgentRepoSerenaHandoffAction -RepositoryDoctor $RepositoryDoctor -HostSummary $HostSummary -Step $currentStep
            }
            'graphify-graph' {
                Get-AgentRepoGraphifyHandoffAction -RepositoryDoctor $RepositoryDoctor -HostSummary $HostSummary -Step $currentStep
            }
            'agents-md' {
                Get-AgentRepoAgentsMdHandoffAction -RepositoryDoctor $RepositoryDoctor -Step $currentStep
            }
            default {
                Get-AgentRepoDefaultHandoffAction -Step $currentStep
            }
        }
    }

    $verifyCommand = New-AgentRepoWorkflowCommand -RepositoryRoot $RepositoryDoctor.RepositoryRoot -Command 'status'

    if (-not $WorkflowStatus.Complete) {
        $actions = @($actions) + @(
            New-AgentRepoHandoffAction `
                -Kind 'verify' `
                -Title 'Verify workflow state' `
                -Command $verifyCommand `
                -Detail 'Run this after completing the handoff action.'
        )
    }

    return [pscustomobject]@{
        RepositoryRoot = $RepositoryDoctor.RepositoryRoot
        TargetPath = $RepositoryDoctor.TargetPath
        Status = $handoffStatus
        Summary = $summary
        Detail = $WorkflowStatus.Detail
        CurrentStep = $currentStep
        Actions = @($actions)
        VerifyCommand = if ($WorkflowStatus.Complete) { '' } else { $verifyCommand }
        WorkflowStatus = $WorkflowStatus
    }
}

function Resolve-AgentRepoWorkflowUntilStepId {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('ensure-presets', 'configure', 'publish-compile-commands', 'build', 'test')]
        [string] $Until
    )

    $spec = @(Get-AgentRepoWorkflowStepSpecByUntilAlias -UntilAlias $Until)

    if ($spec.Count -eq 0) {
        throw "Workflow target alias '$Until' is not defined."
    }

    return $spec[0].Id
}

function Test-AgentRepoWorkflowRunStepAllowed {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Id,

        [Parameter()]
        [switch] $IncludeExplicit
    )

    $spec = @(Get-AgentRepoWorkflowStepSpecById -Id $Id)

    if ($spec.Count -eq 0) {
        return $false
    }

    if ($spec[0].AutoRunLevel -eq 'safe') {
        return $true
    }

    return $IncludeExplicit -and $spec[0].AutoRunLevel -eq 'explicit'
}

function Get-AgentRepoWorkflowRunStatus {
    [CmdletBinding()]
    param(
        [Parameter()]
        [object[]] $ApplyResults = @()
    )

    if (@($ApplyResults | Where-Object { $_.Status -eq 'failed' }).Count -gt 0) {
        return 'failed'
    }

    if (@($ApplyResults | Where-Object { $_.Status -eq 'blocked' }).Count -gt 0) {
        return 'blocked'
    }

    if (@($ApplyResults | Where-Object { $_.Status -eq 'would-apply' }).Count -gt 0) {
        return 'would-apply'
    }

    if (@($ApplyResults | Where-Object { $_.Status -eq 'applied' }).Count -gt 0) {
        return 'applied'
    }

    if (@($ApplyResults | Where-Object { $_.Status -eq 'skipped' }).Count -gt 0) {
        return 'skipped'
    }

    return 'blocked'
}

function New-AgentRepoWorkflowRunResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $StepId,

        [Parameter(Mandatory = $true)]
        [string] $StepName,

        [Parameter(Mandatory = $true)]
        [ValidateSet('applied', 'would-apply', 'skipped', 'blocked', 'failed')]
        [string] $Status,

        [Parameter()]
        [AllowEmptyString()]
        [string] $Command = '',

        [Parameter()]
        [AllowEmptyString()]
        [string] $Detail = '',

        [Parameter()]
        [object[]] $ApplyResults = @()
    )

    return [pscustomobject]@{
        StepId = $StepId
        StepName = $StepName
        Status = $Status
        Command = $Command
        Detail = $Detail
        ApplyResults = @($ApplyResults)
    }
}

function Invoke-AgentRepoWorkflowStep {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [object] $RepositoryDoctor,

        [Parameter(Mandatory = $true)]
        [object] $HostSummary,

        [Parameter(Mandatory = $true)]
        [object] $Step,

        [Parameter()]
        [switch] $IncludeExplicit
    )

    if (-not (Test-AgentRepoWorkflowRunStepAllowed -Id $Step.Id -IncludeExplicit:$IncludeExplicit)) {
        $autoRunLevel = Get-DotfilesObjectPropertyValue -Object $Step -Name 'AutoRunLevel'
        $autoRunLevelDetail = if ([string]::IsNullOrWhiteSpace([string] $autoRunLevel)) { 'unknown' } else { [string] $autoRunLevel }

        return New-AgentRepoWorkflowRunResult `
            -StepId $Step.Id `
            -StepName $Step.Name `
            -Status 'blocked' `
            -Command $Step.Command `
            -Detail "Step '$($Step.Id)' requires AutoRunLevel '$autoRunLevelDetail' and is outside the current run-workflow policy."
    }

    $applyResults = switch ($Step.Id) {
        'cmake-presets' {
            $plan = @(Get-AgentRepoEnsurePresetsPlan -RepositoryDoctor $RepositoryDoctor)
            @(Invoke-AgentRepoEnsurePresetsPlan -RepositoryDoctor $RepositoryDoctor -Plan $plan -WhatIf:$WhatIfPreference)
        }

        'cmake-configure' {
            $plan = @(Get-AgentRepoConfigurePlan -RepositoryDoctor $RepositoryDoctor -HostSummary $HostSummary)
            @(Invoke-AgentRepoConfigurePlan -RepositoryDoctor $RepositoryDoctor -Plan $plan -WhatIf:$WhatIfPreference)
        }

        'publish-compile-commands' {
            $plan = @(Get-AgentRepoPublishCompileCommandsPlan -RepositoryDoctor $RepositoryDoctor)
            @(Invoke-AgentRepoPublishCompileCommandsPlan -RepositoryDoctor $RepositoryDoctor -Plan $plan -WhatIf:$WhatIfPreference)
        }

        'cmake-build' {
            $plan = @(Get-AgentRepoBuildPlan -RepositoryDoctor $RepositoryDoctor -HostSummary $HostSummary)
            @(Invoke-AgentRepoBuildPlan -RepositoryDoctor $RepositoryDoctor -Plan $plan -WhatIf:$WhatIfPreference)
        }

        'cmake-test' {
            $plan = @(Get-AgentRepoTestPlan -RepositoryDoctor $RepositoryDoctor -HostSummary $HostSummary)
            @(Invoke-AgentRepoTestPlan -RepositoryDoctor $RepositoryDoctor -Plan $plan -WhatIf:$WhatIfPreference)
        }
    }

    $status = Get-AgentRepoWorkflowRunStatus -ApplyResults $applyResults
    $detail = if ($applyResults.Count -gt 0) {
        (@($applyResults | ForEach-Object { $_.Detail }) -join ' ')
    }
    else {
        "Step '$($Step.Id)' produced no apply result."
    }

    return New-AgentRepoWorkflowRunResult `
        -StepId $Step.Id `
        -StepName $Step.Name `
        -Status $status `
        -Command $Step.Command `
        -Detail $detail `
        -ApplyResults $applyResults
}

function Get-AgentRepoWorkflowRunSnapshot {
    [CmdletBinding()]
    param(
        [Parameter()]
        [string] $Path = '.'
    )

    $previousWhatIfPreference = $WhatIfPreference
    $WhatIfPreference = $false

    try {
        return Get-AgentRepoDoctorSnapshot -Path $Path
    }
    finally {
        $WhatIfPreference = $previousWhatIfPreference
    }
}

function Invoke-AgentRepoWorkflowNext {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter()]
        [string] $Path = '.',

        [Parameter()]
        [switch] $IncludeExplicit
    )

    $runWhatIfPreference = [bool] $WhatIfPreference
    $snapshot = Get-AgentRepoWorkflowRunSnapshot -Path $Path
    $status = $snapshot.WorkflowStatus
    $currentStep = $status.CurrentStep
    $result = if ($status.Complete) {
        New-AgentRepoWorkflowRunResult `
            -StepId 'workflow' `
            -StepName 'Workflow' `
            -Status 'skipped' `
            -Detail 'Workflow has no required actionable step.'
    }
    elseif ($null -eq $currentStep) {
        New-AgentRepoWorkflowRunResult `
            -StepId 'workflow' `
            -StepName 'Workflow' `
            -Status 'skipped' `
            -Detail 'Workflow has no current step.'
    }
    elseif ($currentStep.Status -eq 'blocked') {
        New-AgentRepoWorkflowRunResult `
            -StepId $currentStep.Id `
            -StepName $currentStep.Name `
            -Status 'blocked' `
            -Command $currentStep.Command `
            -Detail "Workflow step '$($currentStep.Id)' is blocked: $($currentStep.Detail)"
    }
    elseif ($currentStep.Status -eq 'optional') {
        New-AgentRepoWorkflowRunResult `
            -StepId $currentStep.Id `
            -StepName $currentStep.Name `
            -Status 'skipped' `
            -Command $currentStep.Command `
            -Detail "Workflow step '$($currentStep.Id)' is optional and is not run automatically."
    }
    else {
        Invoke-AgentRepoWorkflowStep `
            -RepositoryDoctor $snapshot.RepositoryDoctor `
            -HostSummary $snapshot.HostSummary `
            -Step $currentStep `
            -IncludeExplicit:$IncludeExplicit `
            -WhatIf:$runWhatIfPreference
    }

    return [pscustomobject]@{
        RepositoryRoot = $snapshot.RepositoryDoctor.RepositoryRoot
        TargetPath = $snapshot.RepositoryDoctor.TargetPath
        IncludeExplicit = [bool] $IncludeExplicit
        Complete = [bool] $status.Complete
        CurrentStep = $currentStep
        Result = $result
        WorkflowStatus = $status
    }
}

function Invoke-AgentRepoWorkflow {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter()]
        [string] $Path = '.',

        [Parameter()]
        [ValidateSet('ensure-presets', 'configure', 'publish-compile-commands', 'build', 'test')]
        [string] $Until = 'publish-compile-commands',

        [Parameter()]
        [switch] $IncludeExplicit,

        [Parameter()]
        [ValidateRange(1, 100)]
        [int] $IterationLimit = 10
    )

    $targetStepId = Resolve-AgentRepoWorkflowUntilStepId -Until $Until
    $runWhatIfPreference = [bool] $WhatIfPreference
    $runResults = New-Object System.Collections.Generic.List[object]
    $complete = $false
    $reachedUntil = $false
    $stopDetail = ''
    $latestSnapshot = $null
    $latestWorkflow = $null

    for ($iteration = 1; $iteration -le $IterationLimit; $iteration++) {
        $latestSnapshot = Get-AgentRepoWorkflowRunSnapshot -Path $Path
        $latestWorkflow = Get-AgentRepoWorkflow `
            -RepositoryDoctor $latestSnapshot.RepositoryDoctor `
            -HostSummary $latestSnapshot.HostSummary

        $workflowSteps = @($latestWorkflow.Steps)
        $targetStep = @($workflowSteps | Where-Object { $_.Id -eq $targetStepId } | Select-Object -First 1)

        if ($targetStep.Count -eq 0) {
            $stopDetail = "Workflow target '$targetStepId' was not found."
            $runResults.Add((New-AgentRepoWorkflowRunResult `
                -StepId $targetStepId `
                -StepName $Until `
                -Status 'blocked' `
                -Detail $stopDetail))
            break
        }

        $pendingStep = @(
            $workflowSteps |
                Where-Object { $_.Order -le $targetStep[0].Order -and $_.Status -ne 'done' } |
                Sort-Object Order |
                Select-Object -First 1
        )

        if ($pendingStep.Count -eq 0) {
            $complete = $true
            $reachedUntil = $true
            $stopDetail = "Reached workflow target '$Until'."
            break
        }

        $step = $pendingStep[0]

        if ($step.Status -eq 'blocked') {
            $stopDetail = "Workflow step '$($step.Id)' is blocked: $($step.Detail)"
            $runResults.Add((New-AgentRepoWorkflowRunResult `
                -StepId $step.Id `
                -StepName $step.Name `
                -Status 'blocked' `
                -Command $step.Command `
                -Detail $stopDetail))
            break
        }

        if ($step.Status -eq 'optional') {
            $complete = $true
            $stopDetail = "Stopped at optional workflow step '$($step.Id)'."
            break
        }

        $result = Invoke-AgentRepoWorkflowStep `
            -RepositoryDoctor $latestSnapshot.RepositoryDoctor `
            -HostSummary $latestSnapshot.HostSummary `
            -Step $step `
            -IncludeExplicit:$IncludeExplicit `
            -WhatIf:$runWhatIfPreference

        $runResults.Add($result)

        if ($result.Status -in @('failed', 'blocked')) {
            $stopDetail = $result.Detail
            break
        }

        if ($runWhatIfPreference) {
            $stopDetail = 'WhatIf stops after the next planned step because repository state is unchanged.'
            break
        }
    }

    if ([string]::IsNullOrWhiteSpace($stopDetail)) {
        $stopDetail = 'Stopped after reaching the workflow iteration limit.'
    }

    if ($null -eq $latestSnapshot -or $null -eq $latestWorkflow) {
        $latestSnapshot = Get-AgentRepoWorkflowRunSnapshot -Path $Path
        $latestWorkflow = Get-AgentRepoWorkflow `
            -RepositoryDoctor $latestSnapshot.RepositoryDoctor `
            -HostSummary $latestSnapshot.HostSummary
    }

    $results = @($runResults.ToArray())
    $failed = @($results | Where-Object { $_.Status -in @('failed', 'blocked') })

    return [pscustomobject]@{
        RepositoryRoot = $latestSnapshot.RepositoryDoctor.RepositoryRoot
        TargetPath = $latestSnapshot.RepositoryDoctor.TargetPath
        Until = $Until
        TargetStepId = $targetStepId
        IncludeExplicit = [bool] $IncludeExplicit
        Complete = $complete -and $failed.Count -eq 0
        ReachedUntil = $reachedUntil
        StopDetail = $stopDetail
        Results = $results
        Workflow = $latestWorkflow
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
