#requires -Version 7.0

Set-StrictMode -Version Latest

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

function Format-AgentRepoMarkdownTableValue {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [object] $Value
    )

    $text = if ($null -eq $Value) { '' } else { [string] $Value }

    return $text.Replace('|', '\|').Replace("`r", ' ').Replace("`n", ' ')
}

function Get-AgentRepoCommandCategoryTitle {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Category
    )

    switch ($Category) {
        'inspect' { return 'Inspect' }
        'planning' { return 'Planning' }
        'safe-apply' { return 'Safe Apply' }
        'explicit' { return 'Explicit' }
        'manual' { return 'Manual' }
        'meta' { return 'Meta' }
        default { return $Category }
    }
}

function ConvertTo-AgentRepoUsageMarkdown {
    [CmdletBinding()]
    param(
        [Parameter()]
        [object] $Usage = (Get-AgentRepoUsageModel)
    )

    $lines = New-Object System.Collections.Generic.List[string]

    $lines.Add('# agent-repo')
    $lines.Add('')
    $lines.Add('Repository automation for C++ agent workflows.')
    $lines.Add('')
    $lines.Add('This file is generated from `Get-AgentRepoUsageModel` in `scripts/agents/lib/Agent.RepoCliHelp.ps1`. Update that model and regenerate this content instead of editing command metadata by hand.')
    $lines.Add('')
    $lines.Add('## Usage')
    $lines.Add('')
    $lines.Add('```powershell')

    foreach ($line in @($Usage.Usage)) {
        $lines.Add([string] $line)
    }

    $lines.Add('```')
    $lines.Add('')
    $lines.Add('## Start Sequence')
    $lines.Add('')
    $lines.Add('```powershell')

    foreach ($line in @($Usage.StartSequence)) {
        $lines.Add([string] $line)
    }

    $lines.Add('```')
    $lines.Add('')
    $lines.Add('## Policy Semantics')
    $lines.Add('')
    $lines.Add('- `read-only`: inspects repository or host state and does not modify files.')
    $lines.Add('- `safe`: applies deterministic local repository changes or setup steps intended to be safe for normal automation.')
    $lines.Add('- `safe by default`: runs safe workflow steps unless explicit steps are opted in.')
    $lines.Add('- `explicit`: can run build or test commands and requires an explicit user decision in workflow orchestration.')
    $lines.Add('- `manual`: integrates external agent tooling or guidance and is intentionally left for a human handoff.')
    $lines.Add('')
    $lines.Add('## Minimal New C++ Repository Path')
    $lines.Add('')
    $lines.Add('```powershell')
    $lines.Add('scripts/agents/agent-tools.ps1 doctor -OfferInstall')
    $lines.Add('agent-repo status -Path <repo>')
    $lines.Add('agent-repo run-workflow -Path <repo> -Until publish-compile-commands')
    $lines.Add('agent-repo handoff -Path <repo>')
    $lines.Add('```')
    $lines.Add('')
    $lines.Add('## Commands')

    foreach ($category in @('inspect', 'planning', 'safe-apply', 'explicit', 'manual', 'meta')) {
        $commands = @($Usage.Commands | Where-Object { $_.Category -eq $category })

        if ($commands.Count -eq 0) {
            continue
        }

        $lines.Add('')
        $lines.Add("### $(Get-AgentRepoCommandCategoryTitle -Category $category)")
        $lines.Add('')
        $lines.Add('| Command | Policy | Summary | Example |')
        $lines.Add('| --- | --- | --- | --- |')

        foreach ($command in $commands) {
            $name = Format-AgentRepoMarkdownTableValue -Value $command.Name
            $policy = Format-AgentRepoMarkdownTableValue -Value $command.Policy
            $summary = Format-AgentRepoMarkdownTableValue -Value $command.Summary
            $example = Format-AgentRepoMarkdownTableValue -Value $command.Example
            $lines.Add(('| `{0}` | `{1}` | {2} | `{3}` |' -f $name, $policy, $summary, $example))
        }
    }

    return $lines.ToArray()
}

function Get-AgentRepoUsageMarkdownFileState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path,

        [Parameter()]
        [object] $Usage = (Get-AgentRepoUsageModel)
    )

    $expectedLines = @(ConvertTo-AgentRepoUsageMarkdown -Usage $Usage)
    $actualLines = if (Test-Path -LiteralPath $Path -PathType Leaf) {
        @(Get-Content -LiteralPath $Path)
    }
    else {
        @()
    }
    $expectedText = $expectedLines -join "`n"
    $actualText = $actualLines -join "`n"
    $exists = Test-Path -LiteralPath $Path -PathType Leaf
    $current = $exists -and $actualText -eq $expectedText
    $status = if (-not $exists) {
        'missing'
    }
    elseif (-not $current) {
        'stale'
    }
    else {
        'current'
    }
    $detail = switch ($status) {
        'missing' { "Generated README is missing: $Path" }
        'stale' { "Generated README is stale: $Path" }
        default { "Generated README is current: $Path" }
    }

    return [pscustomobject]@{
        Path = $Path
        Exists = $exists
        Current = $current
        Status = $status
        Detail = $detail
        ExpectedLines = $expectedLines
        ActualLines = $actualLines
    }
}
