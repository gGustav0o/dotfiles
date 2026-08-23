#requires -Version 7.0

[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter()]
    [switch] $Check
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$helpLibrary = Join-Path $PSScriptRoot 'lib\Agent.RepoCliHelp.ps1'
$readmePath = Join-Path $PSScriptRoot 'README.md'

. $helpLibrary

$state = Get-AgentRepoUsageMarkdownFileState -Path $readmePath

if ($Check) {
    if (-not $state.Current) {
        Write-Error $state.Detail
        exit 1
    }

    Write-Host $state.Detail
    exit 0
}

$content = (@($state.ExpectedLines) -join [Environment]::NewLine) + [Environment]::NewLine

if ($PSCmdlet.ShouldProcess($readmePath, 'Update generated agent-repo README')) {
    $encoding = [System.Text.UTF8Encoding]::new($false)
    [System.IO.File]::WriteAllText($readmePath, $content, $encoding)
}

Write-Host "Generated README: $readmePath"
