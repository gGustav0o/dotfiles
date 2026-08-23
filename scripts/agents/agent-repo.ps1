#requires -Version 7.0

[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter(Position = 0)]
    [string] $Command = 'doctor',

    [Parameter()]
    [string] $Path = '.',

    [Parameter()]
    [ValidateSet('ensure-presets', 'configure', 'publish-compile-commands', 'build', 'test')]
    [string] $Until = 'publish-compile-commands',

    [Parameter()]
    [switch] $IncludeExplicit,

    [Parameter()]
    [switch] $Json,

    [Parameter()]
    [switch] $Help
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$agentRepoWhatIf = [bool] $WhatIfPreference
$WhatIfPreference = $false

if ($Json) {
    $InformationPreference = 'SilentlyContinue'
}

if ($Json -and $agentRepoWhatIf) {
    $env:DOTFILES_AGENT_SUPPRESS_SHOULDPROCESS_OUTPUT = '1'
}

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

function New-AgentRepoCommandHelpItem {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [ValidateSet('inspect', 'safe-apply', 'explicit', 'manual', 'planning', 'meta')]
        [string] $Category,

        [Parameter(Mandatory = $true)]
        [string] $Policy,

        [Parameter(Mandatory = $true)]
        [string] $Summary,

        [Parameter(Mandatory = $true)]
        [string] $Example
    )

    return [pscustomobject]@{
        Name = $Name
        Category = $Category
        Policy = $Policy
        Summary = $Summary
        Example = $Example
    }
}

function Get-AgentRepoCommandHelp {
    [CmdletBinding()]
    param()

    return @(
        New-AgentRepoCommandHelpItem -Name 'help' -Category 'meta' -Policy 'read-only' -Summary 'Show this command guide.' -Example 'agent-repo help'
        New-AgentRepoCommandHelpItem -Name 'doctor' -Category 'inspect' -Policy 'read-only' -Summary 'Inspect repository shape, host tools, and integrations.' -Example 'agent-repo doctor -Path <repo>'
        New-AgentRepoCommandHelpItem -Name 'status' -Category 'inspect' -Policy 'read-only' -Summary 'Show normalized workflow state and all steps.' -Example 'agent-repo status -Path <repo>'
        New-AgentRepoCommandHelpItem -Name 'next' -Category 'inspect' -Policy 'read-only' -Summary 'Show the current step and next terminal command.' -Example 'agent-repo next -Path <repo>'
        New-AgentRepoCommandHelpItem -Name 'handoff' -Category 'inspect' -Policy 'read-only' -Summary 'Explain manual or blocked handoff actions.' -Example 'agent-repo handoff -Path <repo>'
        New-AgentRepoCommandHelpItem -Name 'workflow' -Category 'inspect' -Policy 'read-only' -Summary 'Show the raw ordered workflow.' -Example 'agent-repo workflow -Path <repo>'
        New-AgentRepoCommandHelpItem -Name 'init-cpp' -Category 'planning' -Policy 'read-only' -Summary 'Plan the C++ agent workflow without applying changes.' -Example 'agent-repo init-cpp -Path <repo>'
        New-AgentRepoCommandHelpItem -Name 'ensure-presets' -Category 'safe-apply' -Policy 'safe' -Summary 'Create or merge the code-intel CMake presets.' -Example 'agent-repo ensure-presets -Path <repo>'
        New-AgentRepoCommandHelpItem -Name 'configure' -Category 'safe-apply' -Policy 'safe' -Summary 'Configure the code-intel CMake build tree.' -Example 'agent-repo configure -Path <repo>'
        New-AgentRepoCommandHelpItem -Name 'publish-compile-commands' -Category 'safe-apply' -Policy 'safe' -Summary 'Copy generated compile_commands.json to the repository root.' -Example 'agent-repo publish-compile-commands -Path <repo>'
        New-AgentRepoCommandHelpItem -Name 'run-next' -Category 'safe-apply' -Policy 'safe by default' -Summary 'Run exactly the current workflow step when policy allows it.' -Example 'agent-repo run-next -Path <repo>'
        New-AgentRepoCommandHelpItem -Name 'run-workflow' -Category 'safe-apply' -Policy 'safe by default' -Summary 'Run safe workflow steps up to the selected target.' -Example 'agent-repo run-workflow -Path <repo> -Until publish-compile-commands'
        New-AgentRepoCommandHelpItem -Name 'build' -Category 'explicit' -Policy 'explicit' -Summary 'Build the code-intel CMake preset.' -Example 'agent-repo build -Path <repo>'
        New-AgentRepoCommandHelpItem -Name 'test' -Category 'explicit' -Policy 'explicit' -Summary 'Run the code-intel CTest preset.' -Example 'agent-repo test -Path <repo>'
        New-AgentRepoCommandHelpItem -Name 'serena-index' -Category 'manual' -Policy 'manual' -Summary 'Create or update Serena project indexing.' -Example 'agent-repo serena-index -Path <repo>'
        New-AgentRepoCommandHelpItem -Name 'graphify-update' -Category 'manual' -Policy 'manual' -Summary 'Create or update the Graphify code graph.' -Example 'agent-repo graphify-update -Path <repo>'
        New-AgentRepoCommandHelpItem -Name 'ensure-agents-md' -Category 'manual' -Policy 'manual' -Summary 'Create or merge AGENTS.md workflow guidance.' -Example 'agent-repo ensure-agents-md -Path <repo>'
    )
}

function Get-AgentRepoUsageModel {
    [CmdletBinding()]
    param()

    return [pscustomobject]@{
        Tool = 'agent-repo'
        Usage = @(
            'agent-repo help [-Json]'
            'agent-repo <command> -Path <repo> [-Json]'
            'agent-repo run-workflow -Path <repo> -Until publish-compile-commands [-WhatIf]'
        )
        StartSequence = @(
            'scripts/agents/agent-tools.ps1 doctor -OfferInstall'
            'agent-repo status -Path <repo>'
            'agent-repo next -Path <repo>'
            'agent-repo handoff -Path <repo>'
            'agent-repo run-next -Path <repo>'
            'agent-repo run-workflow -Path <repo> -Until publish-compile-commands'
        )
        UntilTargets = @('ensure-presets', 'configure', 'publish-compile-commands', 'build', 'test')
        DefaultCommand = 'doctor'
        Commands = @(Get-AgentRepoCommandHelp)
    }
}

function Write-AgentRepoUsage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Usage
    )

    Write-Host ''
    Write-Host 'agent-repo: repository automation for C++ agent workflows'
    Write-Host ''
    Write-Host 'Usage:'

    foreach ($line in @($Usage.Usage)) {
        Write-Host "  $line"
    }

    Write-Host ''
    Write-Host 'Start sequence:'

    foreach ($line in @($Usage.StartSequence)) {
        Write-Host "  $line"
    }

    foreach ($category in @('inspect', 'planning', 'safe-apply', 'explicit', 'manual', 'meta')) {
        $commands = @($Usage.Commands | Where-Object { $_.Category -eq $category })

        if ($commands.Count -eq 0) {
            continue
        }

        Write-Host ''
        Write-Host "$category commands:"
        Write-DotfilesResultTable `
            -Results $commands `
            -Columns Name, Policy, Summary, Example `
            -StatusForegroundColors @{} `
            -ErrorStatuses @()
    }
}

function Write-AgentRepoWorkflowStepTable {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object[]] $Steps,

        [Parameter()]
        [string[]] $Columns = @('Order', 'Status', 'Name', 'Command', 'Detail')
    )

    Write-DotfilesResultTable `
        -Results $Steps `
        -Columns $Columns `
        -StatusForegroundColors @{
            done = [System.ConsoleColor]::Green
            next = [System.ConsoleColor]::Yellow
            ready = [System.ConsoleColor]::DarkYellow
            optional = [System.ConsoleColor]::DarkGray
            blocked = [System.ConsoleColor]::Red
        } `
        -ErrorStatuses @()
}

function Write-AgentRepoNextStep {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Status
    )

    $currentStep = $Status.CurrentStep
    $nextStep = $Status.NextStep

    Write-Host ''
    Write-Host (Format-AgentRepoWorkflowStatusNextText -Status $Status)

    if ($null -ne $currentStep) {
        Write-Host "Current step: $($currentStep.Id) [$($currentStep.Status)]"
        Write-Host "Policy: $($currentStep.AutoRunLevel)"
    }

    if ($null -ne $nextStep -and -not [string]::IsNullOrWhiteSpace($nextStep.Command)) {
        Write-Host "Command: $($nextStep.Command)"
    }
}

function Write-AgentRepoWorkflowRunResultTable {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object[]] $Results
    )

    Write-DotfilesResultTable `
        -Results $Results `
        -Columns StepId, Status, Command, Detail `
        -StatusForegroundColors @{
            applied = [System.ConsoleColor]::Green
            'would-apply' = [System.ConsoleColor]::DarkYellow
            skipped = [System.ConsoleColor]::DarkGray
            failed = [System.ConsoleColor]::Red
            blocked = [System.ConsoleColor]::Red
        } `
        -ErrorStatuses @('failed', 'blocked')
}

function Write-AgentRepoHandoff {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Handoff
    )

    Write-Host ''
    Write-Host "Repository handoff: $($Handoff.RepositoryRoot)"
    Write-Host "State: $($Handoff.Status)"
    Write-Host $Handoff.Summary

    if ($null -ne $Handoff.CurrentStep) {
        Write-Host "Current step: $($Handoff.CurrentStep.Id) [$($Handoff.CurrentStep.Status)]"
        Write-Host "Policy: $($Handoff.CurrentStep.AutoRunLevel)"
        Write-Host "Detail: $($Handoff.CurrentStep.Detail)"
    }

    $actions = @($Handoff.Actions)

    if ($actions.Count -gt 0) {
        Write-Host ''
        Write-DotfilesResultTable `
            -Results $actions `
            -Columns Kind, Title, Command, Detail `
            -StatusForegroundColors @{
                run = [System.ConsoleColor]::Yellow
                install = [System.ConsoleColor]::DarkYellow
                manual = [System.ConsoleColor]::DarkYellow
                docs = [System.ConsoleColor]::DarkGray
                verify = [System.ConsoleColor]::Green
            } `
            -ErrorStatuses @()
    }
}

function Invoke-AgentRepoCliOperation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [scriptblock] $ScriptBlock
    )

    if ($Json) {
        & $ScriptBlock 6>$null
        return
    }

    & $ScriptBlock
}

$agentRepoUsage = Get-AgentRepoUsageModel

if ($Help) {
    $Command = 'help'
}

$Command = if ([string]::IsNullOrWhiteSpace($Command)) { 'doctor' } else { $Command.ToLowerInvariant() }
$knownCommands = @($agentRepoUsage.Commands | Select-Object -ExpandProperty Name)

if ($Command -notin $knownCommands) {
    if ($Json) {
        [pscustomobject]@{
            Error = 'unknown-command'
            Command = $Command
            Message = "Unknown agent-repo command: $Command"
            KnownCommands = $knownCommands
            Usage = $agentRepoUsage.Usage
        } | ConvertTo-Json -Depth 6
    }
    else {
        [Console]::Error.WriteLine("Unknown agent-repo command: $Command")
        Write-AgentRepoUsage -Usage $agentRepoUsage
    }

    exit 2
}

switch ($Command) {
    'help' {
        if ($Json) {
            $agentRepoUsage | ConvertTo-Json -Depth 6
        }
        else {
            Write-AgentRepoUsage -Usage $agentRepoUsage
        }

        exit 0
    }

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

    'status' {
        $snapshot = Get-AgentRepoDoctorSnapshot -Path $Path
        $status = $snapshot.WorkflowStatus

        if ($Json) {
            $status | ConvertTo-Json -Depth 8
        }
        else {
            Write-Host ''
            Write-Host "Repository status: $($status.RepositoryRoot)"
            Write-Host "State: $($status.Status)"
            Write-Host "Host ready: $($status.HostReady)"
            Write-Host "CMake project: $($status.IsCMakeProject)"
            Write-Host "Progress: done=$($status.Counts.Done), pending=$($status.Counts.Pending), blocked=$($status.Counts.Blocked), optional=$($status.Counts.Optional)"
            Write-Host ''
            Write-AgentRepoWorkflowStepTable `
                -Steps @($status.Steps) `
                -Columns Order, Status, Name, AutoRunLevel, Detail

            Write-AgentRepoNextStep -Status $status
        }

        exit 0
    }

    'next' {
        $snapshot = Get-AgentRepoDoctorSnapshot -Path $Path
        $status = $snapshot.WorkflowStatus

        if ($Json) {
            [pscustomobject]@{
                RepositoryRoot = $status.RepositoryRoot
                TargetPath = $status.TargetPath
                Status = $status.Status
                Detail = $status.Detail
                Complete = $status.Complete
                CurrentStep = $status.CurrentStep
                NextStep = $status.NextStep
                NextCommand = $status.NextCommand
            } | ConvertTo-Json -Depth 8
        }
        else {
            Write-Host ''
            Write-Host "Repository next step: $($status.RepositoryRoot)"
            Write-AgentRepoNextStep -Status $status
        }

        exit 0
    }

    'handoff' {
        $snapshot = Get-AgentRepoDoctorSnapshot -Path $Path
        $handoff = Get-AgentRepoWorkflowHandoff `
            -RepositoryDoctor $snapshot.RepositoryDoctor `
            -HostSummary $snapshot.HostSummary `
            -WorkflowStatus $snapshot.WorkflowStatus

        if ($Json) {
            $handoff | ConvertTo-Json -Depth 8
        }
        else {
            Write-AgentRepoHandoff -Handoff $handoff
        }

        exit 0
    }

    'workflow' {
        $snapshot = Get-AgentRepoDoctorSnapshot -Path $Path
        $workflow = $snapshot.Workflow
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
            Write-AgentRepoWorkflowStepTable -Steps $steps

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

    'run-next' {
        $run = Invoke-AgentRepoCliOperation {
            Invoke-AgentRepoWorkflowNext `
                -Path $Path `
                -IncludeExplicit:$IncludeExplicit `
                -WhatIf:$agentRepoWhatIf
        }
        $result = $run.Result

        if ($Json) {
            $run | ConvertTo-Json -Depth 8
        }
        else {
            Write-Host ''
            Write-Host "Run next workflow step: $($run.RepositoryRoot)"
            Write-Host "Include explicit: $($run.IncludeExplicit)"

            if ($null -ne $run.CurrentStep) {
                Write-Host "Current step: $($run.CurrentStep.Id) [$($run.CurrentStep.Status)]"
                Write-Host "Policy: $($run.CurrentStep.AutoRunLevel)"
            }

            Write-Host ''
            Write-AgentRepoWorkflowRunResultTable -Results @($result)
        }

        if ($result.Status -in @('failed', 'blocked')) {
            exit 1
        }

        exit 0
    }

    'run-workflow' {
        $run = Invoke-AgentRepoCliOperation {
            Invoke-AgentRepoWorkflow `
                -Path $Path `
                -Until $Until `
                -IncludeExplicit:$IncludeExplicit `
                -WhatIf:$agentRepoWhatIf
        }
        $results = @($run.Results)
        $failed = @($results | Where-Object { $_.Status -in @('failed', 'blocked') })

        if ($Json) {
            $run | ConvertTo-Json -Depth 8
        }
        else {
            Write-Host ''
            Write-Host "Run workflow: $($run.RepositoryRoot)"
            Write-Host "Until: $($run.Until)"
            Write-Host "Include explicit: $($run.IncludeExplicit)"

            if ($results.Count -gt 0) {
                Write-AgentRepoWorkflowRunResultTable -Results $results
            }
            else {
                Write-Host 'No workflow steps were applied.'
            }

            Write-Host ''
            Write-Host $run.StopDetail
        }

        if ($failed.Count -gt 0) {
            exit 1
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
            $applyResults = @(Invoke-AgentRepoCliOperation {
                Invoke-AgentRepoEnsurePresetsPlan `
                    -RepositoryDoctor $snapshot.RepositoryDoctor `
                    -Plan $plan `
                    -WhatIf:$agentRepoWhatIf
            })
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
            $applyResults = @(Invoke-AgentRepoCliOperation {
                Invoke-AgentRepoConfigurePlan `
                    -RepositoryDoctor $snapshot.RepositoryDoctor `
                    -Plan $plan `
                    -WhatIf:$agentRepoWhatIf
            })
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
            $applyResults = @(Invoke-AgentRepoCliOperation {
                Invoke-AgentRepoPublishCompileCommandsPlan `
                    -RepositoryDoctor $snapshot.RepositoryDoctor `
                    -Plan $plan `
                    -WhatIf:$agentRepoWhatIf
            })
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
            $applyResults = @(Invoke-AgentRepoCliOperation {
                Invoke-AgentRepoBuildPlan `
                    -RepositoryDoctor $snapshot.RepositoryDoctor `
                    -Plan $plan `
                    -WhatIf:$agentRepoWhatIf
            })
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
            $applyResults = @(Invoke-AgentRepoCliOperation {
                Invoke-AgentRepoTestPlan `
                    -RepositoryDoctor $snapshot.RepositoryDoctor `
                    -Plan $plan `
                    -WhatIf:$agentRepoWhatIf
            })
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
            $applyResults = @(Invoke-AgentRepoCliOperation {
                Invoke-AgentRepoSerenaIndexPlan `
                    -RepositoryDoctor $snapshot.RepositoryDoctor `
                    -Plan $plan `
                    -WhatIf:$agentRepoWhatIf
            })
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
            $applyResults = @(Invoke-AgentRepoCliOperation {
                Invoke-AgentRepoGraphifyUpdatePlan `
                    -RepositoryDoctor $snapshot.RepositoryDoctor `
                    -Plan $plan `
                    -WhatIf:$agentRepoWhatIf
            })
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
            $applyResults = @(Invoke-AgentRepoCliOperation {
                Invoke-AgentRepoEnsureAgentsMdPlan `
                    -RepositoryDoctor $snapshot.RepositoryDoctor `
                    -Plan $plan `
                    -WhatIf:$agentRepoWhatIf
            })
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
