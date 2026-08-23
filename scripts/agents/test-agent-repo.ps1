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

. $toolsLibrary
. $repositoryLibrary
. $cmakeLibrary
. $serenaLibrary
. $graphifyLibrary
. $guidanceLibrary
. $repoPlanLibrary

$script:AgentRepoTestsRun = 0
$script:AgentRepoTestsSkipped = 0

function Assert-AgentRepoTestTrue {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [bool] $Condition,

        [Parameter(Mandatory = $true)]
        [string] $Message
    )

    if (-not $Condition) {
        throw "Assertion failed: $Message"
    }
}

function Assert-AgentRepoTestEqual {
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
        throw "Assertion failed: $Message Expected '$Expected', got '$Actual'."
    }
}

function Skip-AgentRepoTestCheck {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Message
    )

    $script:AgentRepoTestsSkipped++
    Write-Host "[SKIP] $Message"
}

function Invoke-AgentRepoTest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [scriptblock] $Body
    )

    $script:AgentRepoTestsRun++

    try {
        & $Body
        Write-Host "[PASS] $Name"
    }
    catch {
        Write-Host "[FAIL] $Name"
        throw
    }
}

function New-AgentRepoTestToolResult {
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

function Get-AgentRepoHostSummaryResult {
    [CmdletBinding()]
    param()

    $hostResults = @(
        New-AgentRepoTestToolResult -Id 'git'
        New-AgentRepoTestToolResult -Id 'cmake'
        New-AgentRepoTestToolResult -Id 'ninja'
        New-AgentRepoTestToolResult -Id 'uv'
        New-AgentRepoTestToolResult -Id 'codex'
        New-AgentRepoTestToolResult -Id 'serena'
        New-AgentRepoTestToolResult -Id 'vcpkg'
        New-AgentRepoTestToolResult -Id 'msvc-devshell'
        New-AgentRepoTestToolResult -Id 'cl'
        New-AgentRepoTestToolResult -Id 'link'
        New-AgentRepoTestToolResult -Id 'graphify' -Required $false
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

function New-AgentRepoTestFixture {
    [CmdletBinding()]
    param(
        [Parameter()]
        [switch] $WithTests
    )

    $fixtureRoot = Join-Path ([System.IO.Path]::GetTempPath()) "agent-repo-test-$([System.Guid]::NewGuid().ToString('N'))"

    [void] (New-Item -ItemType Directory -Path $fixtureRoot)

    Set-Content `
        -LiteralPath (Join-Path $fixtureRoot 'CMakeLists.txt') `
        -Encoding utf8 `
        -Value @(
            'cmake_minimum_required(VERSION 3.20)'
            'project(agent_repo_fixture LANGUAGES CXX)'
            'add_executable(agent_repo_fixture main.cpp)'
            'enable_testing()'
            'add_test(NAME agent_repo_fixture_runs COMMAND agent_repo_fixture)'
        )

    Set-Content `
        -LiteralPath (Join-Path $fixtureRoot 'main.cpp') `
        -Encoding utf8 `
        -Value 'int main() { return 0; }'

    if ($WithTests) {
        [void] (New-Item -ItemType Directory -Path (Join-Path $fixtureRoot 'tests'))
        Set-Content `
            -LiteralPath (Join-Path $fixtureRoot 'tests\fixture.cpp') `
            -Encoding utf8 `
            -Value 'int fixture_test_marker = 0;'
    }

    return $fixtureRoot
}

function Remove-AgentRepoTestFixture {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    $tempRoot = [System.IO.Path]::GetFullPath([System.IO.Path]::GetTempPath())
    $fixtureRoot = [System.IO.Path]::GetFullPath($Path)
    $fixtureName = [System.IO.Path]::GetFileName($fixtureRoot.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar))

    if (-not $fixtureRoot.StartsWith($tempRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to remove fixture outside temp directory: $fixtureRoot"
    }

    if (-not $fixtureName.StartsWith('agent-repo-test-', [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to remove unexpected fixture directory: $fixtureRoot"
    }

    if (Test-Path -LiteralPath $fixtureRoot) {
        Remove-Item -LiteralPath $fixtureRoot -Recurse -Force
    }
}

function Set-AgentRepoTestGeneratedCompileCommands {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot
    )

    $buildDirectory = Join-Path $RepositoryRoot 'build\code-intel'
    $compileCommandsPath = Join-Path $buildDirectory 'compile_commands.json'
    [void] (New-Item -ItemType Directory -Path $buildDirectory -Force)

    $compileCommands = @(
        [ordered]@{
            directory = $RepositoryRoot
            command = 'cl /c main.cpp'
            file = Join-Path $RepositoryRoot 'main.cpp'
        },
        [ordered]@{
            directory = $RepositoryRoot
            command = 'cl /c tests\fixture.cpp'
            file = Join-Path $RepositoryRoot 'tests\fixture.cpp'
        }
    )

    Set-Content `
        -LiteralPath $compileCommandsPath `
        -Encoding utf8 `
        -Value ((ConvertTo-Json -InputObject $compileCommands -Depth 4) + [Environment]::NewLine)

    return $compileCommandsPath
}

function Initialize-AgentRepoReadyFixture {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot
    )

    [void] (Set-AgentCodeIntelPresetsFile -RepositoryRoot $RepositoryRoot -PlanStatus 'would-create')
    [void] (Set-AgentRepoTestGeneratedCompileCommands -RepositoryRoot $RepositoryRoot)
}

function Get-AgentRepoTestWorkflowStep {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Workflow,

        [Parameter(Mandatory = $true)]
        [string] $Id
    )

    $step = @($Workflow.Steps | Where-Object { $_.Id -eq $Id } | Select-Object -First 1)

    Assert-AgentRepoTestEqual -Actual $step.Count -Expected 1 -Message "Workflow should contain step '$Id'."

    return $step[0]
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
    $fixtureRoot = Join-Path ([System.IO.Path]::GetTempPath()) "agent-repo-test-$([System.Guid]::NewGuid().ToString('N'))"
    [void] (New-Item -ItemType Directory -Path $fixtureRoot)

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

Write-Host "Agent repo tests passed: $script:AgentRepoTestsRun run, $script:AgentRepoTestsSkipped skipped checks."
