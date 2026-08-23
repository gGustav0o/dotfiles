#requires -Version 7.0

[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$agentRepoScript = Join-Path $PSScriptRoot 'agent-repo.ps1'
$testHarness = Join-Path $PSScriptRoot 'test\Agent.RepoTestHarness.ps1'

. $testHarness

function Resolve-AgentRepoCliTestPowerShellRunner {
    [CmdletBinding()]
    param()

    $runnerName = if ($PSVersionTable.PSEdition -eq 'Core') { 'pwsh.exe' } else { 'powershell.exe' }
    $runner = Join-Path $PSHOME $runnerName

    if (Test-Path -LiteralPath $runner -PathType Leaf) {
        return $runner
    }

    throw 'PowerShell runner is not available for agent-repo CLI tests.'
}

function Invoke-AgentRepoCliTestCommand {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string[]] $ArgumentList
    )

    $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = Resolve-AgentRepoCliTestPowerShellRunner
    $startInfo.UseShellExecute = $false
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.CreateNoWindow = $true
    $startInfo.Environment['DOTFILES_AGENT_REPO_TEST_HOST_READY'] = '1'

    foreach ($argument in @('-NoLogo', '-NoProfile', '-NonInteractive', '-File', $agentRepoScript)) {
        [void] $startInfo.ArgumentList.Add($argument)
    }

    foreach ($argument in $ArgumentList) {
        [void] $startInfo.ArgumentList.Add($argument)
    }

    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $startInfo

    try {
        [void] $process.Start()
        $stdout = $process.StandardOutput.ReadToEnd()
        $stderr = $process.StandardError.ReadToEnd()
        $process.WaitForExit()

        return [pscustomobject]@{
            ExitCode = $process.ExitCode
            StdOut = $stdout
            StdErr = $stderr
        }
    }
    finally {
        $process.Dispose()
    }
}

function ConvertFrom-AgentRepoCliJson {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Result
    )

    $stdout = ([string] $Result.StdOut).Trim()

    Assert-AgentRepoTestTrue -Condition (-not [string]::IsNullOrWhiteSpace($stdout)) -Message 'CLI JSON output should not be empty.'
    Assert-AgentRepoTestMatch -Actual $stdout -Pattern '^\s*[\{\[]' -Message 'CLI JSON output should start with a JSON document.'
    Assert-AgentRepoTestEqual -Actual ([string] $Result.StdErr) -Expected '' -Message 'CLI JSON command should not write stderr.'

    return $stdout | ConvertFrom-Json
}

Invoke-AgentRepoTest -Name 'status JSON exposes the current workflow step' -Body {
    $fixtureRoot = New-AgentRepoTestFixture

    try {
        $result = Invoke-AgentRepoCliTestCommand -ArgumentList @('status', '-Path', $fixtureRoot, '-Json')
        $json = ConvertFrom-AgentRepoCliJson -Result $result

        Assert-AgentRepoTestEqual -Actual $result.ExitCode -Expected 0 -Message 'status -Json should exit successfully.'
        Assert-AgentRepoTestEqual -Actual $json.Status -Expected 'actionable' -Message 'Fresh CMake fixture should be actionable.'
        Assert-AgentRepoTestEqual -Actual $json.CurrentStep.Id -Expected 'cmake-presets' -Message 'Current step should be presets.'
        Assert-AgentRepoTestTrue -Condition ([string] $json.NextCommand).Contains('agent-repo ensure-presets') -Message 'Next command should point at ensure-presets.'
    }
    finally {
        Remove-AgentRepoTestFixture -Path $fixtureRoot
    }
}

Invoke-AgentRepoTest -Name 'next JSON keeps current and next step aligned' -Body {
    $fixtureRoot = New-AgentRepoTestFixture

    try {
        $result = Invoke-AgentRepoCliTestCommand -ArgumentList @('next', '-Path', $fixtureRoot, '-Json')
        $json = ConvertFrom-AgentRepoCliJson -Result $result

        Assert-AgentRepoTestEqual -Actual $result.ExitCode -Expected 0 -Message 'next -Json should exit successfully.'
        Assert-AgentRepoTestEqual -Actual $json.CurrentStep.Id -Expected 'cmake-presets' -Message 'Current step should be presets.'
        Assert-AgentRepoTestEqual -Actual $json.NextStep.Id -Expected 'cmake-presets' -Message 'Next actionable step should be presets.'
    }
    finally {
        Remove-AgentRepoTestFixture -Path $fixtureRoot
    }
}

Invoke-AgentRepoTest -Name 'handoff JSON exposes current blocked step and verification action' -Body {
    $fixtureRoot = New-AgentRepoTestNonCMakeFixture

    try {
        $result = Invoke-AgentRepoCliTestCommand -ArgumentList @('handoff', '-Path', $fixtureRoot, '-Json')
        $json = ConvertFrom-AgentRepoCliJson -Result $result
        $actions = @($json.Actions)

        Assert-AgentRepoTestEqual -Actual $result.ExitCode -Expected 0 -Message 'handoff -Json should exit successfully.'
        Assert-AgentRepoTestEqual -Actual $json.Status -Expected 'blocked' -Message 'Non-CMake fixture should be blocked.'
        Assert-AgentRepoTestEqual -Actual $json.CurrentStep.Id -Expected 'cmake-presets' -Message 'Handoff should expose the current step.'
        Assert-AgentRepoTestTrue -Condition (($actions | Where-Object { $_.Kind -eq 'verify' }).Count -eq 1) -Message 'Handoff should include verify action.'
    }
    finally {
        Remove-AgentRepoTestFixture -Path $fixtureRoot
    }
}

Invoke-AgentRepoTest -Name 'run-next WhatIf JSON is clean and leaves files unchanged' -Body {
    $fixtureRoot = New-AgentRepoTestFixture

    try {
        $result = Invoke-AgentRepoCliTestCommand -ArgumentList @('run-next', '-Path', $fixtureRoot, '-WhatIf', '-Json')
        $json = ConvertFrom-AgentRepoCliJson -Result $result

        Assert-AgentRepoTestEqual -Actual $result.ExitCode -Expected 0 -Message 'run-next -WhatIf -Json should exit successfully for a safe step.'
        Assert-AgentRepoTestEqual -Actual $json.CurrentStep.Id -Expected 'cmake-presets' -Message 'Current step should be presets.'
        Assert-AgentRepoTestEqual -Actual $json.Result.Status -Expected 'would-apply' -Message 'WhatIf should report would-apply.'
        Assert-AgentRepoTestTrue -Condition (-not (Test-Path -LiteralPath (Join-Path $fixtureRoot 'CMakePresets.json'))) -Message 'WhatIf should not create CMakePresets.json.'
    }
    finally {
        Remove-AgentRepoTestFixture -Path $fixtureRoot
    }
}

Invoke-AgentRepoTest -Name 'run-next JSON reports blocked current step with failing exit code' -Body {
    $fixtureRoot = New-AgentRepoTestNonCMakeFixture

    try {
        $result = Invoke-AgentRepoCliTestCommand -ArgumentList @('run-next', '-Path', $fixtureRoot, '-WhatIf', '-Json')
        $json = ConvertFrom-AgentRepoCliJson -Result $result

        Assert-AgentRepoTestEqual -Actual $result.ExitCode -Expected 1 -Message 'run-next should fail when the current step is blocked.'
        Assert-AgentRepoTestEqual -Actual $json.CurrentStep.Id -Expected 'cmake-presets' -Message 'Blocked current step should be presets.'
        Assert-AgentRepoTestEqual -Actual $json.Result.Status -Expected 'blocked' -Message 'Missing CMakeLists should block run-next.'
    }
    finally {
        Remove-AgentRepoTestFixture -Path $fixtureRoot
    }
}

Invoke-AgentRepoTest -Name 'run-workflow WhatIf JSON stops after the next safe step' -Body {
    $fixtureRoot = New-AgentRepoTestFixture

    try {
        $result = Invoke-AgentRepoCliTestCommand -ArgumentList @('run-workflow', '-Path', $fixtureRoot, '-Until', 'ensure-presets', '-WhatIf', '-Json')
        $json = ConvertFrom-AgentRepoCliJson -Result $result
        $results = @($json.Results)

        Assert-AgentRepoTestEqual -Actual $result.ExitCode -Expected 0 -Message 'run-workflow -WhatIf -Json should exit successfully for a safe step.'
        Assert-AgentRepoTestEqual -Actual $results.Count -Expected 1 -Message 'WhatIf run should produce one result.'
        Assert-AgentRepoTestEqual -Actual $results[0].StepId -Expected 'cmake-presets' -Message 'First planned step should be presets.'
        Assert-AgentRepoTestEqual -Actual $results[0].Status -Expected 'would-apply' -Message 'WhatIf should report would-apply.'
        Assert-AgentRepoTestTrue -Condition (-not (Test-Path -LiteralPath (Join-Path $fixtureRoot 'CMakePresets.json'))) -Message 'WhatIf should leave fixture unchanged.'
    }
    finally {
        Remove-AgentRepoTestFixture -Path $fixtureRoot
    }
}

Invoke-AgentRepoTest -Name 'run-next applies the current safe step through the CLI' -Body {
    $fixtureRoot = New-AgentRepoTestFixture

    try {
        $result = Invoke-AgentRepoCliTestCommand -ArgumentList @('run-next', '-Path', $fixtureRoot, '-Json')
        $json = ConvertFrom-AgentRepoCliJson -Result $result

        Assert-AgentRepoTestEqual -Actual $result.ExitCode -Expected 0 -Message 'run-next -Json should exit successfully for a safe step.'
        Assert-AgentRepoTestEqual -Actual $json.Result.Status -Expected 'applied' -Message 'CLI run-next should apply presets.'
        Assert-AgentRepoTestTrue -Condition (Test-Path -LiteralPath (Join-Path $fixtureRoot 'CMakePresets.json')) -Message 'CMakePresets.json should be created.'
    }
    finally {
        Remove-AgentRepoTestFixture -Path $fixtureRoot
    }
}

Write-Host (Get-AgentRepoTestSummary -Name 'Agent repo CLI tests')
