#requires -Version 7.0

[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolsLibrary = Join-Path $PSScriptRoot 'lib\Agent.Tools.ps1'
$repositoryLibrary = Join-Path $PSScriptRoot 'lib\Agent.Repository.ps1'
$cmakeLibrary = Join-Path $PSScriptRoot 'lib\Agent.CMake.ps1'
$serenaLibrary = Join-Path $PSScriptRoot 'lib\Agent.Serena.ps1'
$graphifyLibrary = Join-Path $PSScriptRoot 'lib\Agent.Graphify.ps1'
$guidanceLibrary = Join-Path $PSScriptRoot 'lib\Agent.Guidance.ps1'
$repoPlanLibrary = Join-Path $PSScriptRoot 'lib\Agent.RepoPlan.ps1'
$repoCliHelpLibrary = Join-Path $PSScriptRoot 'lib\Agent.RepoCliHelp.ps1'
$testHarness = Join-Path $PSScriptRoot 'test\Agent.RepoTestHarness.ps1'

. $toolsLibrary
. $repositoryLibrary
. $cmakeLibrary
. $serenaLibrary
. $graphifyLibrary
. $guidanceLibrary
. $repoPlanLibrary
. $repoCliHelpLibrary
. $testHarness
Enable-AgentRepoTestHostFixture

function New-AgentRepoTestHandoffStatus {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Step
    )

    return [pscustomobject]@{
        Complete = $false
        CurrentStep = $Step
        Detail = "Current test step '$($Step.Id)' requires handoff."
    }
}

Invoke-AgentRepoTest -Name 'workflow status exposes the current actionable step' -Body {
    $fixtureRoot = New-AgentRepoTestFixture

    try {
        $snapshot = Get-AgentRepoDoctorSnapshot -Path $fixtureRoot
        $status = $snapshot.WorkflowStatus

        Assert-AgentRepoTestEqual -Actual $status.Status -Expected 'actionable' -Message 'Fresh CMake fixture should have an actionable workflow status.'
        Assert-AgentRepoTestEqual -Actual $status.CurrentStep.Id -Expected 'cmake-presets' -Message 'Current step should be CMake presets.'
        Assert-AgentRepoTestEqual -Actual $status.NextStep.Id -Expected 'cmake-presets' -Message 'Next actionable step should be CMake presets.'
        Assert-AgentRepoTestTrue -Condition $status.NextCommand.Contains('agent-repo ensure-presets') -Message 'Next command should point at ensure-presets.'
        Assert-AgentRepoTestEqual -Actual $status.Counts.Pending -Expected 8 -Message 'Fresh fixture should expose pending workflow steps.'
    }
    finally {
        Remove-AgentRepoTestFixture -Path $fixtureRoot
    }
}

Invoke-AgentRepoTest -Name 'workflow status exposes blocked current step' -Body {
    $fixtureRoot = New-AgentRepoTestNonCMakeFixture

    try {
        $snapshot = Get-AgentRepoDoctorSnapshot -Path $fixtureRoot
        $status = $snapshot.WorkflowStatus

        Assert-AgentRepoTestEqual -Actual $status.Status -Expected 'blocked' -Message 'Directory without CMakeLists should be blocked.'
        Assert-AgentRepoTestEqual -Actual $status.CurrentStep.Id -Expected 'cmake-presets' -Message 'Current blocked step should be presets.'
        Assert-AgentRepoTestTrue -Condition ($null -eq $status.NextStep) -Message 'Blocked workflow should not report an actionable next step.'
        Assert-AgentRepoTestTrue -Condition ((Format-AgentRepoWorkflowStatusNextText -Status $status).Contains('Next step blocked')) -Message 'Next text should explain the block.'
    }
    finally {
        Remove-AgentRepoTestFixture -Path $fixtureRoot
    }
}

Invoke-AgentRepoTest -Name 'workflow step specs expose stable automation policy' -Body {
    $specs = @(Get-AgentRepoWorkflowStepSpec)
    $uniqueIds = @($specs | Select-Object -ExpandProperty Id | Sort-Object -Unique)

    Assert-AgentRepoTestEqual -Actual $specs.Count -Expected 10 -Message 'Workflow step count should stay intentional.'
    Assert-AgentRepoTestEqual -Actual $uniqueIds.Count -Expected $specs.Count -Message 'Workflow step ids should be unique.'
    Assert-AgentRepoTestEqual -Actual (Resolve-AgentRepoWorkflowUntilStepId -Until 'ensure-presets') -Expected 'cmake-presets' -Message 'ensure-presets alias should resolve.'
    Assert-AgentRepoTestEqual -Actual (Resolve-AgentRepoWorkflowUntilStepId -Until 'configure') -Expected 'cmake-configure' -Message 'configure alias should resolve.'
    Assert-AgentRepoTestEqual -Actual (Resolve-AgentRepoWorkflowUntilStepId -Until 'publish-compile-commands') -Expected 'publish-compile-commands' -Message 'publish alias should resolve.'
    Assert-AgentRepoTestEqual -Actual (Resolve-AgentRepoWorkflowUntilStepId -Until 'build') -Expected 'cmake-build' -Message 'build alias should resolve.'
    Assert-AgentRepoTestEqual -Actual (Resolve-AgentRepoWorkflowUntilStepId -Until 'test') -Expected 'cmake-test' -Message 'test alias should resolve.'
    Assert-AgentRepoTestTrue -Condition (Test-AgentRepoWorkflowRunStepAllowed -Id 'cmake-presets') -Message 'safe step should be runnable by default.'
    Assert-AgentRepoTestTrue -Condition (-not (Test-AgentRepoWorkflowRunStepAllowed -Id 'cmake-build')) -Message 'explicit build should be blocked by default.'
    Assert-AgentRepoTestTrue -Condition (Test-AgentRepoWorkflowRunStepAllowed -Id 'cmake-build' -IncludeExplicit) -Message 'explicit build should be runnable with IncludeExplicit.'
    Assert-AgentRepoTestTrue -Condition (Test-AgentRepoWorkflowRunStepAllowed -Id 'cmake-test' -IncludeExplicit) -Message 'explicit test should be runnable with IncludeExplicit.'
    Assert-AgentRepoTestTrue -Condition (-not (Test-AgentRepoWorkflowRunStepAllowed -Id 'graphify-graph' -IncludeExplicit)) -Message 'manual step should stay blocked by run-workflow.'
}

Invoke-AgentRepoTest -Name 'repo CLI help model exposes a complete command catalog' -Body {
    $usage = Get-AgentRepoUsageModel
    $commands = @($usage.Commands)
    $uniqueNames = @($commands | Select-Object -ExpandProperty Name | Sort-Object -Unique)
    $invalidCommands = @(
        $commands |
            Where-Object {
                [string]::IsNullOrWhiteSpace($_.Name) -or
                [string]::IsNullOrWhiteSpace($_.Category) -or
                [string]::IsNullOrWhiteSpace($_.Policy) -or
                [string]::IsNullOrWhiteSpace($_.Summary) -or
                [string]::IsNullOrWhiteSpace($_.Example)
            }
    )

    Assert-AgentRepoTestEqual -Actual $usage.Tool -Expected 'agent-repo' -Message 'Usage model should identify the CLI tool.'
    Assert-AgentRepoTestEqual -Actual $uniqueNames.Count -Expected $commands.Count -Message 'Command names should be unique.'
    Assert-AgentRepoTestEqual -Actual $invalidCommands.Count -Expected 0 -Message 'Every command should include user-facing help metadata.'
    Assert-AgentRepoTestTrue -Condition (($commands | Where-Object { $_.Name -eq 'help' -and $_.Category -eq 'meta' }).Count -eq 1) -Message 'Help should be part of the public command catalog.'
    Assert-AgentRepoTestTrue -Condition (($commands | Where-Object { $_.Name -eq 'run-workflow' -and $_.Category -eq 'safe-apply' }).Count -eq 1) -Message 'run-workflow should be categorized as a safe apply command.'
    Assert-AgentRepoTestTrue -Condition (($commands | Where-Object { $_.Name -eq 'graphify-update' -and $_.Category -eq 'manual' }).Count -eq 1) -Message 'Graphify update should remain manual.'
    Assert-AgentRepoTestTrue -Condition @($usage.StartSequence)[0].Contains('agent-tools.ps1 doctor') -Message 'Start sequence should begin with the host tool doctor.'
}

Invoke-AgentRepoTest -Name 'repo CLI README stays generated from the help model' -Body {
    $usage = Get-AgentRepoUsageModel
    $readmePath = Join-Path $PSScriptRoot 'README.md'
    $expected = @(ConvertTo-AgentRepoUsageMarkdown -Usage $usage)
    $actual = @(Get-Content -LiteralPath $readmePath)
    $expectedText = $expected -join "`n"
    $actualText = $actual -join "`n"
    $documentedCommandNames = @(
        $actual |
            ForEach-Object {
                if ($_ -match '^\| `([^`]+)` \|') {
                    $Matches[1]
                }
            } |
            Sort-Object -Unique
    )
    $catalogCommandNames = @($usage.Commands | Select-Object -ExpandProperty Name | Sort-Object -Unique)

    Assert-AgentRepoTestTrue -Condition (Test-Path -LiteralPath $readmePath -PathType Leaf) -Message 'agent-repo README should exist.'
    Assert-AgentRepoTestEqual -Actual $actualText -Expected $expectedText -Message 'agent-repo README should match the generated Markdown renderer output.'
    Assert-AgentRepoTestEqual -Actual $documentedCommandNames.Count -Expected $catalogCommandNames.Count -Message 'README should not add or omit command rows.'

    for ($index = 0; $index -lt $catalogCommandNames.Count; $index++) {
        Assert-AgentRepoTestEqual -Actual $documentedCommandNames[$index] -Expected $catalogCommandNames[$index] -Message 'README command rows should match the command catalog.'
    }
}

Invoke-AgentRepoTest -Name 'handoff exposes host tool blockers from tool metadata' -Body {
    $fixtureRoot = New-AgentRepoTestFixture

    try {
        $repositoryDoctor = Get-AgentRepositoryDoctorResult -Path $fixtureRoot
        $hostResults = @(
            New-AgentToolResult `
                -Id 'cmake' `
                -Name 'CMake' `
                -Status 'missing' `
                -Required $true `
                -Detail 'Command is missing.' `
                -AutoInstallable $true `
                -InstallCommand @('winget', 'install', '--id', 'Kitware.CMake') `
                -DocsUrl 'https://cmake.org/download/'
            New-AgentToolResult `
                -Id 'msvc-devshell' `
                -Name 'MSVC Developer Shell' `
                -Status 'available-not-active' `
                -Required $true `
                -Detail 'Developer shell is not active.' `
                -SuggestedCommands @('vsdev') `
                -DocsUrl 'https://learn.microsoft.com/en-us/cpp/build/building-on-the-command-line'
        )
        $hostSummary = [pscustomobject]@{
            Ready = $false
            Results = $hostResults
            Summary = New-AgentRepositoryDoctorResult `
                -Id 'host-tools' `
                -Name 'Host tools' `
                -Status 'fail' `
                -Detail 'Blocking host tool checks: cmake, msvc-devshell.' `
                -Recommendation 'Run scripts/agents/agent-tools.ps1 doctor -OfferInstall first.'
        }
        $workflow = Get-AgentRepoWorkflow -RepositoryDoctor $repositoryDoctor -HostSummary $hostSummary
        $status = Get-AgentRepoWorkflowStatus -RepositoryDoctor $repositoryDoctor -HostSummary $hostSummary -Workflow $workflow
        $handoff = Get-AgentRepoWorkflowHandoff -RepositoryDoctor $repositoryDoctor -HostSummary $hostSummary -WorkflowStatus $status
        $actions = @($handoff.Actions)

        Assert-AgentRepoTestEqual -Actual $handoff.Status -Expected 'manual' -Message 'Host tools should require manual handoff.'
        Assert-AgentRepoTestEqual -Actual $handoff.CurrentStep.Id -Expected 'host-tools' -Message 'Handoff should target host tools.'
        Assert-AgentRepoTestTrue -Condition (($actions | Where-Object { $_.ToolId -eq 'cmake' -and $_.Kind -eq 'install' }).Count -eq 1) -Message 'CMake action should be installable.'
        Assert-AgentRepoTestTrue -Condition (($actions | Where-Object { $_.ToolId -eq 'msvc-devshell' -and $_.Command -eq 'vsdev' }).Count -eq 1) -Message 'MSVC handoff should include the suggested command.'
        Assert-AgentRepoTestTrue -Condition (($actions | Where-Object { $_.Kind -eq 'verify' }).Count -eq 1) -Message 'Handoff should include verification action.'
    }
    finally {
        Remove-AgentRepoTestFixture -Path $fixtureRoot
    }
}

Invoke-AgentRepoTest -Name 'handoff exposes blocked CMake step without duplicating diagnostics' -Body {
    $fixtureRoot = New-AgentRepoTestNonCMakeFixture

    try {
        $snapshot = Get-AgentRepoDoctorSnapshot -Path $fixtureRoot
        $handoff = Get-AgentRepoWorkflowHandoff `
            -RepositoryDoctor $snapshot.RepositoryDoctor `
            -HostSummary $snapshot.HostSummary `
            -WorkflowStatus $snapshot.WorkflowStatus
        $actions = @($handoff.Actions)

        Assert-AgentRepoTestEqual -Actual $handoff.Status -Expected 'blocked' -Message 'Non-CMake fixture should produce blocked handoff.'
        Assert-AgentRepoTestEqual -Actual $handoff.CurrentStep.Id -Expected 'cmake-presets' -Message 'Blocked step should be presets.'
        Assert-AgentRepoTestTrue -Condition $handoff.Detail.Contains('CMakeLists.txt is missing') -Message 'Handoff should reuse workflow detail.'
        Assert-AgentRepoTestTrue -Condition (($actions | Where-Object { $_.Kind -eq 'verify' }).Count -eq 1) -Message 'Blocked handoff should include verification action.'
    }
    finally {
        Remove-AgentRepoTestFixture -Path $fixtureRoot
    }
}

Invoke-AgentRepoTest -Name 'handoff explains Serena compile commands prerequisite' -Body {
    $fixtureRoot = New-AgentRepoTestFixture

    try {
        $snapshot = Get-AgentRepoDoctorSnapshot -Path $fixtureRoot
        $step = New-AgentRepoWorkflowStep `
            -Order 8 `
            -Id 'serena-project' `
            -Name 'Index Serena project' `
            -Status 'next' `
            -Command (New-AgentRepoWorkflowCommand -RepositoryRoot $fixtureRoot -Command 'serena-index') `
            -Detail 'Serena indexing is ready for handoff.' `
            -PlanStatus 'blocked' `
            -AutoRunLevel 'manual'
        $handoff = Get-AgentRepoWorkflowHandoff `
            -RepositoryDoctor $snapshot.RepositoryDoctor `
            -HostSummary $snapshot.HostSummary `
            -WorkflowStatus (New-AgentRepoTestHandoffStatus -Step $step)
        $actions = @($handoff.Actions)
        $serenaAction = @($actions | Where-Object { $_.PlanStatus -eq 'blocked' -and $_.Command.Contains('publish-compile-commands') })

        Assert-AgentRepoTestEqual -Actual $serenaAction.Count -Expected 1 -Message 'Serena handoff should point at the compile commands prerequisite.'
        Assert-AgentRepoTestTrue -Condition $serenaAction[0].Command.Contains($fixtureRoot) -Message 'Serena prerequisite command should target the concrete repository.'
        Assert-AgentRepoTestTrue -Condition $serenaAction[0].Detail.Contains('compile_commands.json') -Message 'Serena handoff should reuse plan detail.'
    }
    finally {
        Remove-AgentRepoTestFixture -Path $fixtureRoot
    }
}

Invoke-AgentRepoTest -Name 'handoff explains Graphify update command through workflow wrapper' -Body {
    $fixtureRoot = New-AgentRepoTestFixture
    $previousPath = $env:PATH

    try {
        $toolDirectory = Join-Path $fixtureRoot 'tools'
        [void] (New-Item -ItemType Directory -Path $toolDirectory)
        Set-Content -LiteralPath (Join-Path $toolDirectory 'graphify.cmd') -Encoding ascii -Value @('@echo off', 'exit /b 0')
        $env:PATH = "$toolDirectory$([System.IO.Path]::PathSeparator)$previousPath"

        $snapshot = Get-AgentRepoDoctorSnapshot -Path $fixtureRoot
        $step = New-AgentRepoWorkflowStep `
            -Order 9 `
            -Id 'graphify-graph' `
            -Name 'Update Graphify graph' `
            -Status 'next' `
            -Command (New-AgentRepoWorkflowCommand -RepositoryRoot $fixtureRoot -Command 'graphify-update') `
            -Detail 'Graphify graph is ready for handoff.' `
            -PlanStatus 'would-create' `
            -AutoRunLevel 'manual'
        $handoff = Get-AgentRepoWorkflowHandoff `
            -RepositoryDoctor $snapshot.RepositoryDoctor `
            -HostSummary $snapshot.HostSummary `
            -WorkflowStatus (New-AgentRepoTestHandoffStatus -Step $step)
        $actions = @($handoff.Actions)
        $graphifyAction = @($actions | Where-Object { $_.PlanStatus -eq 'would-create' -and $_.Command.Contains('graphify-update') })

        Assert-AgentRepoTestEqual -Actual $graphifyAction.Count -Expected 1 -Message 'Graphify handoff should use the agent-repo workflow command.'
        Assert-AgentRepoTestEqual -Actual $graphifyAction[0].Kind -Expected 'manual' -Message 'Graphify should stay a manual handoff action.'
        Assert-AgentRepoTestTrue -Condition $graphifyAction[0].Detail.Contains('Graphify graph') -Message 'Graphify handoff should reuse plan detail.'
    }
    finally {
        $env:PATH = $previousPath
        Remove-AgentRepoTestFixture -Path $fixtureRoot
    }
}

Invoke-AgentRepoTest -Name 'handoff explains AGENTS.md guidance creation' -Body {
    $fixtureRoot = New-AgentRepoTestFixture

    try {
        $snapshot = Get-AgentRepoDoctorSnapshot -Path $fixtureRoot
        $step = New-AgentRepoWorkflowStep `
            -Order 10 `
            -Id 'agents-md' `
            -Name 'Ensure AGENTS.md guidance' `
            -Status 'next' `
            -Command (New-AgentRepoWorkflowCommand -RepositoryRoot $fixtureRoot -Command 'ensure-agents-md') `
            -Detail 'AGENTS.md guidance is ready for handoff.' `
            -PlanStatus 'would-create' `
            -AutoRunLevel 'manual'
        $handoff = Get-AgentRepoWorkflowHandoff `
            -RepositoryDoctor $snapshot.RepositoryDoctor `
            -HostSummary $snapshot.HostSummary `
            -WorkflowStatus (New-AgentRepoTestHandoffStatus -Step $step)
        $actions = @($handoff.Actions)
        $guidanceAction = @($actions | Where-Object { $_.PlanStatus -eq 'would-create' -and $_.Command.Contains('ensure-agents-md') })

        Assert-AgentRepoTestEqual -Actual $guidanceAction.Count -Expected 1 -Message 'AGENTS.md handoff should use the workflow command.'
        Assert-AgentRepoTestEqual -Actual $guidanceAction[0].Kind -Expected 'manual' -Message 'AGENTS.md should stay a manual handoff action.'
        Assert-AgentRepoTestTrue -Condition $guidanceAction[0].Detail.Contains('Would create AGENTS.md') -Message 'AGENTS.md handoff should reuse plan detail.'
    }
    finally {
        Remove-AgentRepoTestFixture -Path $fixtureRoot
    }
}

Invoke-AgentRepoTest -Name 'run-next WhatIf plans only the current safe step' -Body {
    $fixtureRoot = New-AgentRepoTestFixture

    try {
        $run = Invoke-AgentRepoWorkflowNext -Path $fixtureRoot -WhatIf

        Assert-AgentRepoTestEqual -Actual $run.CurrentStep.Id -Expected 'cmake-presets' -Message 'Current step should be presets.'
        Assert-AgentRepoTestEqual -Actual $run.Result.StepId -Expected 'cmake-presets' -Message 'Run result should target presets.'
        Assert-AgentRepoTestEqual -Actual $run.Result.Status -Expected 'would-apply' -Message 'WhatIf should not write presets.'
        Assert-AgentRepoTestTrue -Condition (-not (Test-Path -LiteralPath (Join-Path $fixtureRoot 'CMakePresets.json'))) -Message 'WhatIf should leave fixture unchanged.'
    }
    finally {
        Remove-AgentRepoTestFixture -Path $fixtureRoot
    }
}

Invoke-AgentRepoTest -Name 'run-next applies the current safe step' -Body {
    $fixtureRoot = New-AgentRepoTestFixture

    try {
        $run = Invoke-AgentRepoWorkflowNext -Path $fixtureRoot

        Assert-AgentRepoTestEqual -Actual $run.CurrentStep.Id -Expected 'cmake-presets' -Message 'Current step should be presets.'
        Assert-AgentRepoTestEqual -Actual $run.Result.StepId -Expected 'cmake-presets' -Message 'Run result should target presets.'
        Assert-AgentRepoTestEqual -Actual $run.Result.Status -Expected 'applied' -Message 'Presets should be applied.'
        Assert-AgentRepoTestTrue -Condition (Test-Path -LiteralPath (Join-Path $fixtureRoot 'CMakePresets.json')) -Message 'CMakePresets.json should be created.'
    }
    finally {
        Remove-AgentRepoTestFixture -Path $fixtureRoot
    }
}

Invoke-AgentRepoTest -Name 'run-next reports blocked current step without applying' -Body {
    $fixtureRoot = Join-Path ([System.IO.Path]::GetTempPath()) "agent-repo-test-$([System.Guid]::NewGuid().ToString('N'))"
    [void] (New-Item -ItemType Directory -Path $fixtureRoot)

    try {
        $run = Invoke-AgentRepoWorkflowNext -Path $fixtureRoot -WhatIf

        Assert-AgentRepoTestEqual -Actual $run.CurrentStep.Id -Expected 'cmake-presets' -Message 'Current step should be presets.'
        Assert-AgentRepoTestEqual -Actual $run.Result.StepId -Expected 'cmake-presets' -Message 'Blocked result should target presets.'
        Assert-AgentRepoTestEqual -Actual $run.Result.Status -Expected 'blocked' -Message 'Missing CMakeLists should block run-next.'
        Assert-AgentRepoTestTrue -Condition $run.Result.Detail.Contains('CMakeLists.txt is missing') -Message 'Blocked result should explain the missing CMakeLists.'
    }
    finally {
        Remove-AgentRepoTestFixture -Path $fixtureRoot
    }
}

Invoke-AgentRepoTest -Name 'run-workflow WhatIf plans only the next safe presets step' -Body {
    $fixtureRoot = New-AgentRepoTestFixture

    try {
        $run = Invoke-AgentRepoWorkflow -Path $fixtureRoot -Until 'ensure-presets' -WhatIf
        $results = @($run.Results)

        Assert-AgentRepoTestEqual -Actual $results.Count -Expected 1 -Message 'WhatIf should stop after the next planned step.'
        Assert-AgentRepoTestEqual -Actual $results[0].StepId -Expected 'cmake-presets' -Message 'First planned step should create presets.'
        Assert-AgentRepoTestEqual -Actual $results[0].Status -Expected 'would-apply' -Message 'WhatIf should not write presets.'
        Assert-AgentRepoTestTrue -Condition (-not (Test-Path -LiteralPath (Join-Path $fixtureRoot 'CMakePresets.json'))) -Message 'WhatIf should leave fixture unchanged.'
    }
    finally {
        Remove-AgentRepoTestFixture -Path $fixtureRoot
    }
}

Invoke-AgentRepoTest -Name 'run-workflow can apply the safe presets step independently' -Body {
    $fixtureRoot = New-AgentRepoTestFixture

    try {
        $run = Invoke-AgentRepoWorkflow -Path $fixtureRoot -Until 'ensure-presets'
        $results = @($run.Results)

        Assert-AgentRepoTestEqual -Actual $results.Count -Expected 1 -Message 'One apply result should be produced.'
        Assert-AgentRepoTestEqual -Actual $results[0].StepId -Expected 'cmake-presets' -Message 'Applied step should be presets.'
        Assert-AgentRepoTestEqual -Actual $results[0].Status -Expected 'applied' -Message 'Presets should be applied.'
        Assert-AgentRepoTestTrue -Condition (Test-Path -LiteralPath (Join-Path $fixtureRoot 'CMakePresets.json')) -Message 'CMakePresets.json should be created.'
        Assert-AgentRepoTestTrue -Condition $run.Complete -Message 'Run should complete at the ensure-presets target.'
        Assert-AgentRepoTestTrue -Condition $run.ReachedUntil -Message 'Run should report that the target was reached.'
    }
    finally {
        Remove-AgentRepoTestFixture -Path $fixtureRoot
    }
}

Invoke-AgentRepoTest -Name 'manual workflow steps stay blocked even with IncludeExplicit' -Body {
    $fixtureRoot = New-AgentRepoTestFixture

    try {
        $snapshot = Get-AgentRepoDoctorSnapshot -Path $fixtureRoot
        $step = New-AgentRepoWorkflowStep `
            -Order 9 `
            -Id 'graphify-graph' `
            -Name 'Update Graphify graph' `
            -Status 'next' `
            -Command 'agent-repo graphify-update -Path <repo>' `
            -AutoRunLevel 'manual'

        $result = Invoke-AgentRepoWorkflowStep `
            -RepositoryDoctor $snapshot.RepositoryDoctor `
            -HostSummary $snapshot.HostSummary `
            -Step $step `
            -IncludeExplicit `
            -WhatIf

        Assert-AgentRepoTestEqual -Actual $result.Status -Expected 'blocked' -Message 'Manual step should remain blocked.'
    }
    finally {
        Remove-AgentRepoTestFixture -Path $fixtureRoot
    }
}

Invoke-AgentRepoTest -Name 'explicit build requires IncludeExplicit before WhatIf apply' -Body {
    $fixtureRoot = New-AgentRepoTestFixture

    try {
        Initialize-AgentRepoReadyFixture -RepositoryRoot $fixtureRoot

        $snapshot = Get-AgentRepoDoctorSnapshot -Path $fixtureRoot
        $workflow = Get-AgentRepoWorkflow -RepositoryDoctor $snapshot.RepositoryDoctor -HostSummary $snapshot.HostSummary
        $step = Get-AgentRepoTestWorkflowStep -Workflow $workflow -Id 'cmake-build'

        Assert-AgentRepoTestEqual -Actual $step.AutoRunLevel -Expected 'explicit' -Message 'Build step should be explicit.'

        $blocked = Invoke-AgentRepoWorkflowStep `
            -RepositoryDoctor $snapshot.RepositoryDoctor `
            -HostSummary $snapshot.HostSummary `
            -Step $step `
            -WhatIf

        Assert-AgentRepoTestEqual -Actual $blocked.Status -Expected 'blocked' -Message 'Build should be blocked without IncludeExplicit.'

        if ($null -eq (Get-Command cmake -ErrorAction SilentlyContinue)) {
            Skip-AgentRepoTestCheck -Message 'cmake is not available; skipping build WhatIf apply check.'
            return
        }

        $wouldApply = Invoke-AgentRepoWorkflowStep `
            -RepositoryDoctor $snapshot.RepositoryDoctor `
            -HostSummary $snapshot.HostSummary `
            -Step $step `
            -IncludeExplicit `
            -WhatIf

        Assert-AgentRepoTestEqual -Actual $wouldApply.Status -Expected 'would-apply' -Message 'Build should reach WhatIf apply with IncludeExplicit.'
    }
    finally {
        Remove-AgentRepoTestFixture -Path $fixtureRoot
    }
}

Invoke-AgentRepoTest -Name 'explicit test requires IncludeExplicit before WhatIf apply' -Body {
    $fixtureRoot = New-AgentRepoTestFixture -WithTests

    try {
        Initialize-AgentRepoReadyFixture -RepositoryRoot $fixtureRoot

        $snapshot = Get-AgentRepoDoctorSnapshot -Path $fixtureRoot
        $workflow = Get-AgentRepoWorkflow -RepositoryDoctor $snapshot.RepositoryDoctor -HostSummary $snapshot.HostSummary
        $step = Get-AgentRepoTestWorkflowStep -Workflow $workflow -Id 'cmake-test'

        Assert-AgentRepoTestEqual -Actual $step.AutoRunLevel -Expected 'explicit' -Message 'Test step should be explicit.'
        Assert-AgentRepoTestEqual -Actual $step.UntilAlias -Expected 'test' -Message 'Test step should expose the test target alias.'

        $blocked = Invoke-AgentRepoWorkflowStep `
            -RepositoryDoctor $snapshot.RepositoryDoctor `
            -HostSummary $snapshot.HostSummary `
            -Step $step `
            -WhatIf

        Assert-AgentRepoTestEqual -Actual $blocked.Status -Expected 'blocked' -Message 'CTest should be blocked without IncludeExplicit.'

        if ($null -eq (Get-Command ctest -ErrorAction SilentlyContinue)) {
            Skip-AgentRepoTestCheck -Message 'ctest is not available; skipping CTest WhatIf apply check.'
            return
        }

        $wouldApply = Invoke-AgentRepoWorkflowStep `
            -RepositoryDoctor $snapshot.RepositoryDoctor `
            -HostSummary $snapshot.HostSummary `
            -Step $step `
            -IncludeExplicit `
            -WhatIf

        Assert-AgentRepoTestEqual -Actual $wouldApply.Status -Expected 'would-apply' -Message 'CTest should reach WhatIf apply with IncludeExplicit.'
    }
    finally {
        Remove-AgentRepoTestFixture -Path $fixtureRoot
    }
}

Write-Host (Get-AgentRepoTestSummary -Name 'Agent repo tests')
