#requires -Version 7.0

[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter(Position = 0)]
    [ValidateSet('doctor', 'workflow', 'init-cpp', 'ensure-presets', 'configure', 'publish-compile-commands', 'build', 'test', 'serena-index', 'graphify-update', 'ensure-agents-md')]
    [string] $Command = 'doctor',

    [Parameter()]
    [string] $Path = '.',

    [Parameter()]
    [switch] $Json
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolsLibrary = Join-Path $PSScriptRoot 'lib\Agent.Tools.ps1'
$repositoryLibrary = Join-Path $PSScriptRoot 'lib\Agent.Repository.ps1'
$cmakeLibrary = Join-Path $PSScriptRoot 'lib\Agent.CMake.ps1'
$serenaLibrary = Join-Path $PSScriptRoot 'lib\Agent.Serena.ps1'
$graphifyLibrary = Join-Path $PSScriptRoot 'lib\Agent.Graphify.ps1'
$guidanceLibrary = Join-Path $PSScriptRoot 'lib\Agent.Guidance.ps1'
$repoPlanLibrary = Join-Path $PSScriptRoot 'lib\Agent.RepoPlan.ps1'
$progressLibrary = Join-Path (Split-Path -Parent $PSScriptRoot) 'lib\progress.ps1'

. $toolsLibrary
. $repositoryLibrary
. $cmakeLibrary
. $serenaLibrary
. $graphifyLibrary
. $guidanceLibrary
. $repoPlanLibrary
. $progressLibrary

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

function Get-AgentRepoHostSummaryResult {
    [CmdletBinding()]
    param()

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

    if (-not $HostSummary.Ready) {
        return 'Next step: run scripts/agents/agent-tools.ps1 doctor -OfferInstall.'
    }

    if (-not $RepositoryDoctor.Shape.HasCMakeLists) {
        return 'Next step: C++/CMake onboarding is not applicable until CMakeLists.txt exists.'
    }

    $generatedDatabase = @($AllResults | Where-Object { $_.Id -eq 'generated-compile-commands' } | Select-Object -First 1)
    $rootDatabase = @($AllResults | Where-Object { $_.Id -eq 'root-compile-commands' } | Select-Object -First 1)

    if ($rootDatabase.Count -gt 0 -and $rootDatabase[0].Status -eq 'found') {
        return "Next step: run agent-repo build -Path `"$($RepositoryDoctor.RepositoryRoot)`" -WhatIf, then agent-repo test, agent-repo serena-index, agent-repo graphify-update, and agent-repo ensure-agents-md."
    }

    if ($generatedDatabase.Count -gt 0 -and $generatedDatabase[0].Status -eq 'found') {
        return "Next step: run agent-repo publish-compile-commands -Path `"$($RepositoryDoctor.RepositoryRoot)`" -WhatIf."
    }

    return "Next step: run agent-repo ensure-presets -Path `"$($RepositoryDoctor.RepositoryRoot)`" -WhatIf, then run configure after presets are ready."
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

    return [pscustomobject]@{
        RepositoryDoctor = $repositoryDoctor
        HostSummary = $hostSummary
        Results = $allResults
        NextStep = Get-AgentRepoNextStep -RepositoryDoctor $repositoryDoctor -HostSummary $hostSummary -AllResults $allResults
    }
}

switch ($Command) {
    'doctor' {
        $snapshot = Get-AgentRepoDoctorSnapshot -Path $Path
        $allResults = @($snapshot.Results)

        if ($Json) {
            [pscustomobject]@{
                RepositoryRoot = $snapshot.RepositoryDoctor.RepositoryRoot
                TargetPath = $snapshot.RepositoryDoctor.TargetPath
                Results = $allResults
                NextStep = $snapshot.NextStep
            } | ConvertTo-Json -Depth 6
        }
        else {
            Write-Host ''
            Write-Host "Repository doctor: $($snapshot.RepositoryDoctor.RepositoryRoot)"
            Write-DotfilesResultTable `
                -Results $allResults `
                -Columns Id, Status, Detail, Recommendation `
                -StatusForegroundColors @{
                    missing = [System.ConsoleColor]::DarkYellow
                    partial = [System.ConsoleColor]::DarkYellow
                    warn = [System.ConsoleColor]::DarkYellow
                    fail = [System.ConsoleColor]::Red
                    'not-applicable' = [System.ConsoleColor]::DarkGray
                } `
                -ErrorStatuses @('fail')

            Write-Host ''
            Write-Host $snapshot.NextStep
        }

        $blocking = @($allResults | Where-Object { $_.Status -eq 'fail' })

        if ($blocking.Count -gt 0) {
            exit 1
        }

        exit 0
    }

    'workflow' {
        $snapshot = Get-AgentRepoDoctorSnapshot -Path $Path
        $workflow = Get-AgentRepoWorkflow `
            -RepositoryDoctor $snapshot.RepositoryDoctor `
            -HostSummary $snapshot.HostSummary
        $steps = @($workflow.Steps)

        if ($Json) {
            [pscustomobject]@{
                RepositoryRoot = $snapshot.RepositoryDoctor.RepositoryRoot
                TargetPath = $snapshot.RepositoryDoctor.TargetPath
                Complete = $workflow.Complete
                NextCommand = $workflow.NextCommand
                Steps = $steps
            } | ConvertTo-Json -Depth 6
        }
        else {
            Write-Host ''
            Write-Host "Repository workflow: $($snapshot.RepositoryDoctor.RepositoryRoot)"
            Write-DotfilesResultTable `
                -Results $steps `
                -Columns Order, Status, Name, Command, Detail `
                -StatusForegroundColors @{
                    done = [System.ConsoleColor]::Green
                    next = [System.ConsoleColor]::Yellow
                    ready = [System.ConsoleColor]::DarkYellow
                    optional = [System.ConsoleColor]::DarkGray
                    blocked = [System.ConsoleColor]::Red
                } `
                -ErrorStatuses @()

            Write-Host ''

            if ([string]::IsNullOrWhiteSpace($workflow.NextCommand)) {
                Write-Host 'Next command: none. Workflow has no required actionable step.'
            }
            else {
                Write-Host "Next command: $($workflow.NextCommand)"
            }
        }

        exit 0
    }

    'init-cpp' {
        $snapshot = Get-AgentRepoDoctorSnapshot -Path $Path
        $plan = @(Get-AgentRepoInitCppPlan `
            -RepositoryDoctor $snapshot.RepositoryDoctor `
            -HostSummary $snapshot.HostSummary `
            -DoctorResults $snapshot.Results)
        $blocked = @($plan | Where-Object { $_.Status -eq 'blocked' })

        if ($Json) {
            [pscustomobject]@{
                RepositoryRoot = $snapshot.RepositoryDoctor.RepositoryRoot
                TargetPath = $snapshot.RepositoryDoctor.TargetPath
                PlanningOnly = $true
                Steps = $plan
            } | ConvertTo-Json -Depth 6
        }
        else {
            Write-Host ''
            Write-Host "C++ init plan: $($snapshot.RepositoryDoctor.RepositoryRoot)"
            Write-DotfilesResultTable `
                -Results $plan `
                -Columns Id, Status, Target, Detail, Command `
                -StatusForegroundColors @{
                    'would-run' = [System.ConsoleColor]::DarkYellow
                    'would-create' = [System.ConsoleColor]::DarkYellow
                    'would-merge' = [System.ConsoleColor]::DarkYellow
                    'would-copy' = [System.ConsoleColor]::DarkYellow
                    skipped = [System.ConsoleColor]::DarkGray
                    blocked = [System.ConsoleColor]::Red
                } `
                -ErrorStatuses @('blocked')

            Write-Host ''
            Write-Host 'Planning only: init-cpp does not modify files or run commands.'
            Write-Host 'Apply the first step with: agent-repo ensure-presets -Path <repo>'
        }

        if ($blocked.Count -gt 0) {
            exit 1
        }

        exit 0
    }

    'ensure-presets' {
        $snapshot = Get-AgentRepoDoctorSnapshot -Path $Path
        $plan = @(Get-AgentRepoEnsurePresetsPlan -RepositoryDoctor $snapshot.RepositoryDoctor)
        $blocked = @($plan | Where-Object { $_.Status -eq 'blocked' })
        $applyResults = @()

        if ($blocked.Count -eq 0) {
            $applyResults = @(Invoke-AgentRepoEnsurePresetsPlan `
                -RepositoryDoctor $snapshot.RepositoryDoctor `
                -Plan $plan `
                -WhatIf:$WhatIfPreference)
        }

        if ($Json) {
            [pscustomobject]@{
                RepositoryRoot = $snapshot.RepositoryDoctor.RepositoryRoot
                TargetPath = $snapshot.RepositoryDoctor.TargetPath
                Steps = $plan
                ApplyResults = $applyResults
            } | ConvertTo-Json -Depth 6
        }
        else {
            Write-Host ''
            Write-Host "CMake presets plan: $($snapshot.RepositoryDoctor.RepositoryRoot)"
            Write-DotfilesResultTable `
                -Results $plan `
                -Columns Id, Status, Target, Detail `
                -StatusForegroundColors @{
                    'would-create' = [System.ConsoleColor]::DarkYellow
                    'would-merge' = [System.ConsoleColor]::DarkYellow
                    skipped = [System.ConsoleColor]::DarkGray
                    blocked = [System.ConsoleColor]::Red
                } `
                -ErrorStatuses @('blocked')

            if ($applyResults.Count -gt 0) {
                Write-Host ''
                Write-Host 'Apply results'
                Write-DotfilesResultTable `
                    -Results $applyResults `
                    -Columns Id, Status, Target, Detail `
                    -StatusForegroundColors @{
                        applied = [System.ConsoleColor]::Green
                        'would-apply' = [System.ConsoleColor]::DarkYellow
                        skipped = [System.ConsoleColor]::DarkGray
                        blocked = [System.ConsoleColor]::Red
                    } `
                    -ErrorStatuses @('blocked')
            }
        }

        $failed = @($applyResults | Where-Object { $_.Status -eq 'blocked' })

        if ($blocked.Count -gt 0 -or $failed.Count -gt 0) {
            exit 1
        }

        exit 0
    }

    'configure' {
        $snapshot = Get-AgentRepoDoctorSnapshot -Path $Path
        $plan = @(Get-AgentRepoConfigurePlan `
            -RepositoryDoctor $snapshot.RepositoryDoctor `
            -HostSummary $snapshot.HostSummary)
        $blocked = @($plan | Where-Object { $_.Status -eq 'blocked' })
        $applyResults = @()

        if ($blocked.Count -eq 0) {
            $applyResults = @(Invoke-AgentRepoConfigurePlan `
                -RepositoryDoctor $snapshot.RepositoryDoctor `
                -Plan $plan `
                -WhatIf:$WhatIfPreference)
        }

        if ($Json) {
            [pscustomobject]@{
                RepositoryRoot = $snapshot.RepositoryDoctor.RepositoryRoot
                TargetPath = $snapshot.RepositoryDoctor.TargetPath
                Steps = $plan
                ApplyResults = $applyResults
            } | ConvertTo-Json -Depth 6
        }
        else {
            Write-Host ''
            Write-Host "CMake configure plan: $($snapshot.RepositoryDoctor.RepositoryRoot)"
            Write-DotfilesResultTable `
                -Results $plan `
                -Columns Id, Status, Target, Detail, Command `
                -StatusForegroundColors @{
                    'would-run' = [System.ConsoleColor]::DarkYellow
                    blocked = [System.ConsoleColor]::Red
                } `
                -ErrorStatuses @('blocked')

            if ($applyResults.Count -gt 0) {
                Write-Host ''
                Write-Host 'Configure results'
                Write-DotfilesResultTable `
                    -Results $applyResults `
                    -Columns Id, Status, Target, Detail, CompileCommandsStatus `
                    -StatusForegroundColors @{
                        applied = [System.ConsoleColor]::Green
                        'would-apply' = [System.ConsoleColor]::DarkYellow
                        failed = [System.ConsoleColor]::Red
                        blocked = [System.ConsoleColor]::Red
                    } `
                    -ErrorStatuses @('failed', 'blocked')
            }
        }

        $failed = @($applyResults | Where-Object { $_.Status -in @('failed', 'blocked') })

        if ($blocked.Count -gt 0 -or $failed.Count -gt 0) {
            exit 1
        }

        exit 0
    }

    'publish-compile-commands' {
        $snapshot = Get-AgentRepoDoctorSnapshot -Path $Path
        $plan = @(Get-AgentRepoPublishCompileCommandsPlan -RepositoryDoctor $snapshot.RepositoryDoctor)
        $blocked = @($plan | Where-Object { $_.Status -eq 'blocked' })
        $applyResults = @()

        if ($blocked.Count -eq 0) {
            $applyResults = @(Invoke-AgentRepoPublishCompileCommandsPlan `
                -RepositoryDoctor $snapshot.RepositoryDoctor `
                -Plan $plan `
                -WhatIf:$WhatIfPreference)
        }

        if ($Json) {
            [pscustomobject]@{
                RepositoryRoot = $snapshot.RepositoryDoctor.RepositoryRoot
                TargetPath = $snapshot.RepositoryDoctor.TargetPath
                Steps = $plan
                ApplyResults = $applyResults
            } | ConvertTo-Json -Depth 6
        }
        else {
            Write-Host ''
            Write-Host "Compile commands publish plan: $($snapshot.RepositoryDoctor.RepositoryRoot)"
            Write-DotfilesResultTable `
                -Results $plan `
                -Columns Id, Status, Target, Detail, Command `
                -StatusForegroundColors @{
                    'would-copy' = [System.ConsoleColor]::DarkYellow
                    skipped = [System.ConsoleColor]::DarkGray
                    blocked = [System.ConsoleColor]::Red
                } `
                -ErrorStatuses @('blocked')

            if ($applyResults.Count -gt 0) {
                Write-Host ''
                Write-Host 'Publish results'
                Write-DotfilesResultTable `
                    -Results $applyResults `
                    -Columns Id, Status, Target, Detail, Entries `
                    -StatusForegroundColors @{
                        applied = [System.ConsoleColor]::Green
                        'would-apply' = [System.ConsoleColor]::DarkYellow
                        skipped = [System.ConsoleColor]::DarkGray
                        failed = [System.ConsoleColor]::Red
                        blocked = [System.ConsoleColor]::Red
                    } `
                    -ErrorStatuses @('failed', 'blocked')
            }
        }

        $failed = @($applyResults | Where-Object { $_.Status -in @('failed', 'blocked') })

        if ($blocked.Count -gt 0 -or $failed.Count -gt 0) {
            exit 1
        }

        exit 0
    }

    'build' {
        $snapshot = Get-AgentRepoDoctorSnapshot -Path $Path
        $plan = @(Get-AgentRepoBuildPlan `
            -RepositoryDoctor $snapshot.RepositoryDoctor `
            -HostSummary $snapshot.HostSummary)
        $blocked = @($plan | Where-Object { $_.Status -eq 'blocked' })
        $applyResults = @()

        if ($blocked.Count -eq 0) {
            $applyResults = @(Invoke-AgentRepoBuildPlan `
                -RepositoryDoctor $snapshot.RepositoryDoctor `
                -Plan $plan `
                -WhatIf:$WhatIfPreference)
        }

        if ($Json) {
            [pscustomobject]@{
                RepositoryRoot = $snapshot.RepositoryDoctor.RepositoryRoot
                TargetPath = $snapshot.RepositoryDoctor.TargetPath
                Steps = $plan
                ApplyResults = $applyResults
            } | ConvertTo-Json -Depth 6
        }
        else {
            Write-Host ''
            Write-Host "CMake build plan: $($snapshot.RepositoryDoctor.RepositoryRoot)"
            Write-DotfilesResultTable `
                -Results $plan `
                -Columns Id, Status, Target, Detail, Command `
                -StatusForegroundColors @{
                    'would-run' = [System.ConsoleColor]::DarkYellow
                    blocked = [System.ConsoleColor]::Red
                } `
                -ErrorStatuses @('blocked')

            if ($applyResults.Count -gt 0) {
                Write-Host ''
                Write-Host 'Build results'
                Write-DotfilesResultTable `
                    -Results $applyResults `
                    -Columns Id, Status, Target, Detail, ExitCode `
                    -StatusForegroundColors @{
                        applied = [System.ConsoleColor]::Green
                        'would-apply' = [System.ConsoleColor]::DarkYellow
                        failed = [System.ConsoleColor]::Red
                        blocked = [System.ConsoleColor]::Red
                    } `
                    -ErrorStatuses @('failed', 'blocked')
            }
        }

        $failed = @($applyResults | Where-Object { $_.Status -in @('failed', 'blocked') })

        if ($blocked.Count -gt 0 -or $failed.Count -gt 0) {
            exit 1
        }

        exit 0
    }

    'test' {
        $snapshot = Get-AgentRepoDoctorSnapshot -Path $Path
        $plan = @(Get-AgentRepoTestPlan `
            -RepositoryDoctor $snapshot.RepositoryDoctor `
            -HostSummary $snapshot.HostSummary)
        $blocked = @($plan | Where-Object { $_.Status -eq 'blocked' })
        $applyResults = @()

        if ($blocked.Count -eq 0) {
            $applyResults = @(Invoke-AgentRepoTestPlan `
                -RepositoryDoctor $snapshot.RepositoryDoctor `
                -Plan $plan `
                -WhatIf:$WhatIfPreference)
        }

        if ($Json) {
            [pscustomobject]@{
                RepositoryRoot = $snapshot.RepositoryDoctor.RepositoryRoot
                TargetPath = $snapshot.RepositoryDoctor.TargetPath
                Steps = $plan
                ApplyResults = $applyResults
            } | ConvertTo-Json -Depth 6
        }
        else {
            Write-Host ''
            Write-Host "CMake test plan: $($snapshot.RepositoryDoctor.RepositoryRoot)"
            Write-DotfilesResultTable `
                -Results $plan `
                -Columns Id, Status, Target, Detail, Command `
                -StatusForegroundColors @{
                    'would-run' = [System.ConsoleColor]::DarkYellow
                    blocked = [System.ConsoleColor]::Red
                } `
                -ErrorStatuses @('blocked')

            if ($applyResults.Count -gt 0) {
                Write-Host ''
                Write-Host 'Test results'
                Write-DotfilesResultTable `
                    -Results $applyResults `
                    -Columns Id, Status, Target, Detail, ExitCode `
                    -StatusForegroundColors @{
                        applied = [System.ConsoleColor]::Green
                        'would-apply' = [System.ConsoleColor]::DarkYellow
                        failed = [System.ConsoleColor]::Red
                        blocked = [System.ConsoleColor]::Red
                    } `
                    -ErrorStatuses @('failed', 'blocked')
            }
        }

        $failed = @($applyResults | Where-Object { $_.Status -in @('failed', 'blocked') })

        if ($blocked.Count -gt 0 -or $failed.Count -gt 0) {
            exit 1
        }

        exit 0
    }

    'serena-index' {
        $snapshot = Get-AgentRepoDoctorSnapshot -Path $Path
        $plan = @(Get-AgentRepoSerenaIndexPlan `
            -RepositoryDoctor $snapshot.RepositoryDoctor `
            -HostSummary $snapshot.HostSummary)
        $blocked = @($plan | Where-Object { $_.Status -eq 'blocked' })
        $applyResults = @()

        if ($blocked.Count -eq 0) {
            $applyResults = @(Invoke-AgentRepoSerenaIndexPlan `
                -RepositoryDoctor $snapshot.RepositoryDoctor `
                -Plan $plan `
                -WhatIf:$WhatIfPreference)
        }

        if ($Json) {
            [pscustomobject]@{
                RepositoryRoot = $snapshot.RepositoryDoctor.RepositoryRoot
                TargetPath = $snapshot.RepositoryDoctor.TargetPath
                Steps = $plan
                ApplyResults = $applyResults
            } | ConvertTo-Json -Depth 6
        }
        else {
            Write-Host ''
            Write-Host "Serena index plan: $($snapshot.RepositoryDoctor.RepositoryRoot)"
            Write-DotfilesResultTable `
                -Results $plan `
                -Columns Id, Status, Target, Detail, Command `
                -StatusForegroundColors @{
                    'would-create' = [System.ConsoleColor]::DarkYellow
                    'would-run' = [System.ConsoleColor]::DarkYellow
                    blocked = [System.ConsoleColor]::Red
                } `
                -ErrorStatuses @('blocked')

            if ($applyResults.Count -gt 0) {
                Write-Host ''
                Write-Host 'Serena results'
                Write-DotfilesResultTable `
                    -Results $applyResults `
                    -Columns Id, Status, Target, Detail, ProjectStatus, ExitCode `
                    -StatusForegroundColors @{
                        applied = [System.ConsoleColor]::Green
                        'would-apply' = [System.ConsoleColor]::DarkYellow
                        failed = [System.ConsoleColor]::Red
                        blocked = [System.ConsoleColor]::Red
                    } `
                    -ErrorStatuses @('failed', 'blocked')
            }
        }

        $failed = @($applyResults | Where-Object { $_.Status -in @('failed', 'blocked') })

        if ($blocked.Count -gt 0 -or $failed.Count -gt 0) {
            exit 1
        }

        exit 0
    }

    'graphify-update' {
        $snapshot = Get-AgentRepoDoctorSnapshot -Path $Path
        $plan = @(Get-AgentRepoGraphifyUpdatePlan -RepositoryDoctor $snapshot.RepositoryDoctor)
        $blocked = @($plan | Where-Object { $_.Status -eq 'blocked' })
        $applyResults = @()

        if ($blocked.Count -eq 0) {
            $applyResults = @(Invoke-AgentRepoGraphifyUpdatePlan `
                -RepositoryDoctor $snapshot.RepositoryDoctor `
                -Plan $plan `
                -WhatIf:$WhatIfPreference)
        }

        if ($Json) {
            [pscustomobject]@{
                RepositoryRoot = $snapshot.RepositoryDoctor.RepositoryRoot
                TargetPath = $snapshot.RepositoryDoctor.TargetPath
                Steps = $plan
                ApplyResults = $applyResults
            } | ConvertTo-Json -Depth 6
        }
        else {
            Write-Host ''
            Write-Host "Graphify update plan: $($snapshot.RepositoryDoctor.RepositoryRoot)"
            Write-DotfilesResultTable `
                -Results $plan `
                -Columns Id, Status, Target, Detail, Command `
                -StatusForegroundColors @{
                    'would-create' = [System.ConsoleColor]::DarkYellow
                    'would-run' = [System.ConsoleColor]::DarkYellow
                    blocked = [System.ConsoleColor]::Red
                } `
                -ErrorStatuses @('blocked')

            if ($applyResults.Count -gt 0) {
                Write-Host ''
                Write-Host 'Graphify results'
                Write-DotfilesResultTable `
                    -Results $applyResults `
                    -Columns Id, Status, Target, Detail, GraphStatus, ReportStatus, ExitCode `
                    -StatusForegroundColors @{
                        applied = [System.ConsoleColor]::Green
                        'would-apply' = [System.ConsoleColor]::DarkYellow
                        failed = [System.ConsoleColor]::Red
                        blocked = [System.ConsoleColor]::Red
                    } `
                    -ErrorStatuses @('failed', 'blocked')
            }
        }

        $failed = @($applyResults | Where-Object { $_.Status -in @('failed', 'blocked') })

        if ($blocked.Count -gt 0 -or $failed.Count -gt 0) {
            exit 1
        }

        exit 0
    }

    'ensure-agents-md' {
        $snapshot = Get-AgentRepoDoctorSnapshot -Path $Path
        $plan = @(Get-AgentRepoEnsureAgentsMdPlan -RepositoryDoctor $snapshot.RepositoryDoctor)
        $blocked = @($plan | Where-Object { $_.Status -eq 'blocked' })
        $applyResults = @()

        if ($blocked.Count -eq 0) {
            $applyResults = @(Invoke-AgentRepoEnsureAgentsMdPlan `
                -RepositoryDoctor $snapshot.RepositoryDoctor `
                -Plan $plan `
                -WhatIf:$WhatIfPreference)
        }

        if ($Json) {
            [pscustomobject]@{
                RepositoryRoot = $snapshot.RepositoryDoctor.RepositoryRoot
                TargetPath = $snapshot.RepositoryDoctor.TargetPath
                Steps = $plan
                ApplyResults = $applyResults
            } | ConvertTo-Json -Depth 6
        }
        else {
            Write-Host ''
            Write-Host "AGENTS.md plan: $($snapshot.RepositoryDoctor.RepositoryRoot)"
            Write-DotfilesResultTable `
                -Results $plan `
                -Columns Id, Status, Target, Detail, Command `
                -StatusForegroundColors @{
                    'would-create' = [System.ConsoleColor]::DarkYellow
                    'would-merge' = [System.ConsoleColor]::DarkYellow
                    skipped = [System.ConsoleColor]::DarkGray
                    blocked = [System.ConsoleColor]::Red
                } `
                -ErrorStatuses @('blocked')

            if ($applyResults.Count -gt 0) {
                Write-Host ''
                Write-Host 'AGENTS.md results'
                Write-DotfilesResultTable `
                    -Results $applyResults `
                    -Columns Id, Status, Target, Detail, BlockStatus `
                    -StatusForegroundColors @{
                        applied = [System.ConsoleColor]::Green
                        'would-apply' = [System.ConsoleColor]::DarkYellow
                        skipped = [System.ConsoleColor]::DarkGray
                        failed = [System.ConsoleColor]::Red
                        blocked = [System.ConsoleColor]::Red
                    } `
                    -ErrorStatuses @('failed', 'blocked')
            }
        }

        $failed = @($applyResults | Where-Object { $_.Status -in @('failed', 'blocked') })

        if ($blocked.Count -gt 0 -or $failed.Count -gt 0) {
            exit 1
        }

        exit 0
    }
}
