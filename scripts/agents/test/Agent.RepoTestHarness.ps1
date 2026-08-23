#requires -Version 7.0

Set-StrictMode -Version Latest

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

function Assert-AgentRepoTestMatch {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        $Actual,

        [Parameter(Mandatory = $true)]
        [string] $Pattern,

        [Parameter(Mandatory = $true)]
        [string] $Message
    )

    if ([string] $Actual -notmatch $Pattern) {
        throw "Assertion failed: $Message Expected value to match '$Pattern', got '$Actual'."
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

function Enable-AgentRepoTestHostFixture {
    [CmdletBinding()]
    param()

    $env:DOTFILES_AGENT_REPO_TEST_HOST_READY = '1'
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

function New-AgentRepoTestNonCMakeFixture {
    [CmdletBinding()]
    param()

    $fixtureRoot = Join-Path ([System.IO.Path]::GetTempPath()) "agent-repo-test-$([System.Guid]::NewGuid().ToString('N'))"
    [void] (New-Item -ItemType Directory -Path $fixtureRoot)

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

function Get-AgentRepoTestSummary {
    [CmdletBinding()]
    param(
        [Parameter()]
        [string] $Name = 'Agent repo tests'
    )

    return "$Name passed: $script:AgentRepoTestsRun run, $script:AgentRepoTestsSkipped skipped checks."
}
