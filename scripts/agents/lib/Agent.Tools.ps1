#requires -Version 7.0

Set-StrictMode -Version Latest

$script:AgentToolsRepositoryRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$script:AgentToolsExtensionsLibrary = Join-Path $script:AgentToolsRepositoryRoot 'scripts\lib\extensions.ps1'
$script:AgentToolsVisualStudioLibrary = Join-Path $PSScriptRoot 'Agent.VisualStudio.ps1'

if (-not (Test-Path -LiteralPath $script:AgentToolsExtensionsLibrary)) {
    throw "Dotfiles extension library is missing: $script:AgentToolsExtensionsLibrary"
}

if (-not (Test-Path -LiteralPath $script:AgentToolsVisualStudioLibrary)) {
    throw "Agent Visual Studio library is missing: $script:AgentToolsVisualStudioLibrary"
}

. $script:AgentToolsExtensionsLibrary
. $script:AgentToolsVisualStudioLibrary

function Test-AgentShouldProcessOutputSuppressed {
    [CmdletBinding()]
    param()

    return $WhatIfPreference -and [string]::Equals($env:DOTFILES_AGENT_SUPPRESS_SHOULDPROCESS_OUTPUT, '1', [System.StringComparison]::Ordinal)
}

function Invoke-AgentShouldProcess {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.Management.Automation.PSCmdlet] $Cmdlet,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string] $Target,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string] $Action
    )

    if (Test-AgentShouldProcessOutputSuppressed) {
        return $false
    }

    return $Cmdlet.ShouldProcess($Target, $Action)
}

function New-AgentToolResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Id,

        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [ValidateSet('found', 'missing', 'partial', 'available-not-active', 'missing-workload', 'blocked', 'manual', 'error')]
        [string] $Status,

        [Parameter()]
        [bool] $Required = $true,

        [Parameter()]
        [AllowEmptyString()]
        [string] $Version = '',

        [Parameter()]
        [AllowEmptyString()]
        [string] $Source = '',

        [Parameter()]
        [AllowEmptyString()]
        [string] $Detail = '',

        [Parameter()]
        [AllowEmptyString()]
        [string] $InstallKind = 'none',

        [Parameter()]
        [AllowEmptyString()]
        [string] $InstallHint = '',

        [Parameter()]
        [AllowEmptyString()]
        [string] $RemediationCommand = '',

        [Parameter()]
        [bool] $AutoInstallable = $false,

        [Parameter()]
        [AllowEmptyString()]
        [string] $PackageManager = '',

        [Parameter()]
        [string[]] $InstallCommand = @(),

        [Parameter()]
        [string[]] $SuggestedCommands = @(),

        [Parameter()]
        [AllowEmptyString()]
        [string] $DocsUrl = '',

        [Parameter()]
        [AllowEmptyString()]
        [string] $DownloadUrl = '',

        [Parameter()]
        [AllowEmptyString()]
        [string] $ManualReason = ''
    )

    return [pscustomobject]@{
        Id = $Id
        Name = $Name
        Status = $Status
        Required = $Required
        Version = $Version
        Source = $Source
        Detail = $Detail
        InstallKind = $InstallKind
        InstallHint = $InstallHint
        RemediationCommand = $RemediationCommand
        AutoInstallable = $AutoInstallable
        PackageManager = $PackageManager
        InstallCommand = @($InstallCommand)
        SuggestedCommands = @($SuggestedCommands)
        DocsUrl = $DocsUrl
        DownloadUrl = $DownloadUrl
        ManualReason = $ManualReason
    }
}

function Get-AgentCommandToolSpec {
    [CmdletBinding()]
    param()

    return @(
        [pscustomobject]@{
            Id = 'git'
            Name = 'Git'
            Command = 'git'
            Arguments = @('--version')
            Required = $true
            InstallKind = 'package-manager'
            InstallHint = 'winget install --id Git.Git --exact --source winget'
            AutoInstallable = $true
            PackageManager = 'winget'
            InstallCommand = @('winget', 'install', '--id', 'Git.Git', '--exact', '--source', 'winget', '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity')
            DocsUrl = 'https://git-scm.com/install/windows'
            DownloadUrl = 'https://git-scm.com/download/win'
        }
        [pscustomobject]@{
            Id = 'cmake'
            Name = 'CMake'
            Command = 'cmake'
            Arguments = @('--version')
            Required = $true
            InstallKind = 'package-manager'
            InstallHint = 'winget install --id Kitware.CMake --exact --source winget'
            AutoInstallable = $true
            PackageManager = 'winget'
            InstallCommand = @('winget', 'install', '--id', 'Kitware.CMake', '--exact', '--source', 'winget', '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity')
            DocsUrl = 'https://cmake.org/download/'
            DownloadUrl = 'https://cmake.org/download/'
        }
        [pscustomobject]@{
            Id = 'ninja'
            Name = 'Ninja'
            Command = 'ninja'
            Arguments = @('--version')
            Required = $true
            InstallKind = 'package-manager'
            InstallHint = 'winget install --id Ninja-build.Ninja --exact --source winget'
            AutoInstallable = $true
            PackageManager = 'winget'
            InstallCommand = @('winget', 'install', '--id', 'Ninja-build.Ninja', '--exact', '--source', 'winget', '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity')
            DocsUrl = 'https://ninja-build.org/'
            DownloadUrl = 'https://github.com/ninja-build/ninja/releases'
        }
        [pscustomobject]@{
            Id = 'uv'
            Name = 'uv'
            Command = 'uv'
            Arguments = @('--version')
            Required = $true
            InstallKind = 'package-manager'
            InstallHint = 'winget install --id astral-sh.uv --exact --source winget'
            AutoInstallable = $true
            PackageManager = 'winget'
            InstallCommand = @('winget', 'install', '--id', 'astral-sh.uv', '--exact', '--source', 'winget', '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity')
            DocsUrl = 'https://docs.astral.sh/uv/getting-started/installation/'
            DownloadUrl = 'https://docs.astral.sh/uv/getting-started/installation/'
        }
        [pscustomobject]@{
            Id = 'codex'
            Name = 'Codex CLI'
            Command = 'codex'
            Arguments = @('--version')
            Required = $true
            InstallKind = 'manual'
            InstallHint = 'Install Codex manually using the official installer or npm.'
            AutoInstallable = $false
            PackageManager = ''
            InstallCommand = @()
            SuggestedCommands = @(
                'powershell -ExecutionPolicy ByPass -c "irm https://chatgpt.com/codex/install.ps1 | iex"',
                'npm install -g @openai/codex'
            )
            DocsUrl = 'https://developers.openai.com/codex'
            DownloadUrl = 'https://github.com/openai/codex'
            ManualReason = 'Codex installation/authentication is user-owned and may depend on ChatGPT sign-in, npm, or direct installer preference.'
        }
        [pscustomobject]@{
            Id = 'serena'
            Name = 'Serena CLI'
            Command = 'serena'
            Arguments = @('--version')
            Required = $true
            InstallKind = 'manual'
            InstallHint = 'Install Serena manually from cloned source, or configure an explicit uvx/uv run command for Serena usage.'
            AutoInstallable = $false
            PackageManager = ''
            InstallCommand = @()
            SuggestedCommands = @(
                'git clone https://github.com/oraios/serena D:\Development\tools\serena',
                'uv run --directory D:\Development\tools\serena serena --help',
                'uvx -p 3.13 --from git+https://github.com/oraios/serena serena --help'
            )
            DocsUrl = 'https://oraios.github.io/serena/02-usage/020_running.html'
            DownloadUrl = 'https://github.com/oraios/serena'
            ManualReason = 'Serena can be run through an installed CLI, a cloned uv workspace, uvx, or Docker; choose the run model explicitly before project indexing.'
        }
        [pscustomobject]@{
            Id = 'graphify'
            Name = 'Graphify CLI'
            Command = 'graphify'
            Arguments = @('--version')
            Required = $false
            InstallKind = 'manual'
            InstallHint = 'Install Graphify manually, for example through uv tool, before running agent-repo graphify-update.'
            AutoInstallable = $false
            PackageManager = ''
            InstallCommand = @()
            SuggestedCommands = @(
                'uv tool install --upgrade graphifyy',
                'python -m pip install --upgrade graphifyy'
            )
            DocsUrl = 'https://github.com/safishamsi/graphify'
            DownloadUrl = 'https://pypi.org/project/graphifyy/'
            ManualReason = 'Graphify is useful for agent codebase maps, but should not block CMake configure/build/test or Serena indexing.'
        }
        [pscustomobject]@{
            Id = 'vcpkg'
            Name = 'vcpkg'
            Command = 'vcpkg'
            Arguments = @('version')
            Required = $true
            InstallKind = 'manual'
            InstallHint = 'Clone microsoft/vcpkg, run bootstrap-vcpkg.bat, and set VCPKG_ROOT.'
            AutoInstallable = $false
            PackageManager = ''
            InstallCommand = @()
            SuggestedCommands = @(
                'git clone https://github.com/microsoft/vcpkg.git D:\Development\tools\vcpkg',
                'D:\Development\tools\vcpkg\bootstrap-vcpkg.bat',
                '[Environment]::SetEnvironmentVariable("VCPKG_ROOT", "D:\Development\tools\vcpkg", "User")'
            )
            DocsUrl = 'https://learn.microsoft.com/en-us/vcpkg/get_started/get-started-vs'
            DownloadUrl = 'https://github.com/microsoft/vcpkg'
            ManualReason = 'vcpkg root location, bootstrap timing, and user-level VCPKG_ROOT/PATH policy should be chosen explicitly.'
        }
    )
}

function Get-AgentToolSpecResultMetadata {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Spec
    )

    $installKind = Get-DotfilesObjectPropertyValue -Object $Spec -Name 'InstallKind'
    $installHint = Get-DotfilesObjectPropertyValue -Object $Spec -Name 'InstallHint'
    $autoInstallable = Get-DotfilesObjectPropertyValue -Object $Spec -Name 'AutoInstallable'
    $packageManager = Get-DotfilesObjectPropertyValue -Object $Spec -Name 'PackageManager'
    $installCommand = Get-DotfilesObjectPropertyValue -Object $Spec -Name 'InstallCommand'
    $suggestedCommands = Get-DotfilesObjectPropertyValue -Object $Spec -Name 'SuggestedCommands'
    $docsUrl = Get-DotfilesObjectPropertyValue -Object $Spec -Name 'DocsUrl'
    $downloadUrl = Get-DotfilesObjectPropertyValue -Object $Spec -Name 'DownloadUrl'
    $manualReason = Get-DotfilesObjectPropertyValue -Object $Spec -Name 'ManualReason'

    return @{
        InstallKind = if ($null -eq $installKind) { '' } else { [string] $installKind }
        InstallHint = if ($null -eq $installHint) { '' } else { [string] $installHint }
        AutoInstallable = if ($null -eq $autoInstallable) { $false } else { [bool] $autoInstallable }
        PackageManager = if ($null -eq $packageManager) { '' } else { [string] $packageManager }
        InstallCommand = @($installCommand)
        SuggestedCommands = @($suggestedCommands)
        DocsUrl = if ($null -eq $docsUrl) { '' } else { [string] $docsUrl }
        DownloadUrl = if ($null -eq $downloadUrl) { '' } else { [string] $downloadUrl }
        ManualReason = if ($null -eq $manualReason) { '' } else { [string] $manualReason }
    }
}

function Get-AgentOutputFirstLine {
    [CmdletBinding()]
    param(
        [Parameter()]
        [object[]] $StdOutTail = @(),

        [Parameter()]
        [object[]] $StdErrTail = @()
    )

    $line = @(
        @($StdOutTail + $StdErrTail) |
            Where-Object { -not [string]::IsNullOrWhiteSpace([string] $_) } |
            Select-Object -First 1
    )

    if ($line.Count -eq 0) {
        return ''
    }

    return [string] $line[0]
}

function Invoke-AgentCommandToolProbe {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.Management.Automation.CommandInfo] $Command,

        [Parameter()]
        [string[]] $ArgumentList = @()
    )

    if ($Command.CommandType -eq [System.Management.Automation.CommandTypes]::ExternalScript) {
        try {
            $output = @(& $Command.Source @ArgumentList 2>&1)
            $exitCode = if ($?) { 0 } elseif ($null -ne $LASTEXITCODE) { $LASTEXITCODE } else { 1 }

            return New-DotfilesExternalCommandResult `
                -ExitCode $exitCode `
                -StdOut ($output -join [Environment]::NewLine) `
                -TailLineLimit 8
        }
        catch {
            throw
        }
    }

    return Invoke-DotfilesExternalCommand `
        -FilePath $Command.Source `
        -ArgumentList $ArgumentList `
        -OutputMode Capture `
        -TimeoutSeconds 15 `
        -TailLineLimit 8
}

function Test-AgentCommandTool {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Spec
    )

    $commandResolution = Resolve-DotfilesExternalCommand -Name $Spec.Command
    $command = $commandResolution.Command
    $metadata = Get-AgentToolSpecResultMetadata -Spec $Spec

    if (-not $commandResolution.Found -or $null -eq $command) {
        return New-AgentToolResult `
            -Id $Spec.Id `
            -Name $Spec.Name `
            -Status 'missing' `
            -Required ([bool] $Spec.Required) `
            -Detail $commandResolution.Detail `
            @metadata
    }

    try {
        $result = Invoke-AgentCommandToolProbe `
            -Command $command `
            -ArgumentList @($Spec.Arguments)
    }
    catch {
        return New-AgentToolResult `
            -Id $Spec.Id `
            -Name $Spec.Name `
            -Status 'error' `
            -Required ([bool] $Spec.Required) `
            -Source $command.Source `
            -Detail $_.Exception.Message `
            @metadata
    }

    if ($result.TimedOut -or $result.ExitCode -ne 0) {
        $detail = Format-DotfilesExternalCommandFailureDetail `
            -CommandName $Spec.Command `
            -ExitCode $result.ExitCode `
            -TimedOut $result.TimedOut `
            -StartFailed $result.StartFailed `
            -StartError $result.StartError `
            -TimeoutSeconds 15 `
            -StdOutTail $result.StdOutTail `
            -StdErrTail $result.StdErrTail

        return New-AgentToolResult `
            -Id $Spec.Id `
            -Name $Spec.Name `
            -Status 'error' `
            -Required ([bool] $Spec.Required) `
            -Source $command.Source `
            -Detail $detail `
            @metadata
    }

    $version = Get-AgentOutputFirstLine -StdOutTail $result.StdOutTail -StdErrTail $result.StdErrTail

    return New-AgentToolResult `
        -Id $Spec.Id `
        -Name $Spec.Name `
        -Status 'found' `
        -Required ([bool] $Spec.Required) `
        -Version $version `
        -Source $command.Source `
        -Detail $version `
        -InstallKind 'none'
}

function Test-AgentVcpkgTool {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Spec
    )

    $metadata = Get-AgentToolSpecResultMetadata -Spec $Spec
    $result = Test-AgentCommandTool -Spec $Spec

    if ($result.Status -ne 'found') {
        return $result
    }

    if ([string]::IsNullOrWhiteSpace($env:VCPKG_ROOT)) {
        return New-AgentToolResult `
            -Id $result.Id `
            -Name $result.Name `
            -Status 'partial' `
            -Required $result.Required `
            -Version $result.Version `
            -Source $result.Source `
            -Detail "$($result.Detail); VCPKG_ROOT is not set." `
            -RemediationCommand '$env:VCPKG_ROOT = "<path-to-vcpkg>"' `
            @metadata
    }

    $toolchain = Join-Path $env:VCPKG_ROOT 'scripts\buildsystems\vcpkg.cmake'

    if (-not (Test-Path -LiteralPath $toolchain)) {
        return New-AgentToolResult `
            -Id $result.Id `
            -Name $result.Name `
            -Status 'partial' `
            -Required $result.Required `
            -Version $result.Version `
            -Source $result.Source `
            -Detail "$($result.Detail); vcpkg toolchain file is missing: $toolchain" `
            @metadata
    }

    return New-AgentToolResult `
        -Id $result.Id `
        -Name $result.Name `
        -Status 'found' `
        -Required $result.Required `
        -Version $result.Version `
        -Source $result.Source `
        -Detail "$($result.Detail); VCPKG_ROOT=$env:VCPKG_ROOT" `
        -InstallKind 'none'
}

function Test-AgentMsvcDevShell {
    [CmdletBinding()]
    param()

    $state = Get-AgentVisualStudioNativeToolsState

    return New-AgentToolResult `
        -Id 'msvc-devshell' `
        -Name 'MSVC Developer Shell' `
        -Status $state.Status `
        -Required $true `
        -Version $state.Version `
        -Source $state.Source `
        -Detail $state.Detail `
        -InstallKind $state.InstallKind `
        -InstallHint $state.InstallHint `
        -RemediationCommand $state.RemediationCommand `
        -AutoInstallable $false `
        -PackageManager '' `
        -InstallCommand @() `
        -SuggestedCommands @('vsdev') `
        -DocsUrl 'https://learn.microsoft.com/en-us/cpp/build/building-on-the-command-line' `
        -DownloadUrl 'https://visualstudio.microsoft.com/vs/features/cplusplus/' `
        -ManualReason 'Visual Studio installation, C++ workload selection, and Developer Shell activation should stay under explicit user control.'
}

function New-AgentMsvcProvidedToolResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('cl', 'link')]
        [string] $Id,

        [Parameter(Mandatory = $true)]
        [object] $MsvcState
    )

    $command = Get-Command $Id -ErrorAction SilentlyContinue

    if ($MsvcState.Status -eq 'found' -and $null -ne $command) {
        return New-AgentToolResult `
            -Id $Id `
            -Name $Id `
            -Status 'found' `
            -Required $true `
            -Source $command.Source `
            -Detail "Provided by active msvc-devshell. $($command.Source)" `
            -InstallKind 'none'
    }

    return New-AgentToolResult `
        -Id $Id `
        -Name $Id `
        -Status 'blocked' `
        -Required $true `
        -Detail "Provided by msvc-devshell. $($MsvcState.Detail)" `
        -InstallKind $MsvcState.InstallKind `
        -InstallHint $MsvcState.InstallHint `
        -RemediationCommand $MsvcState.RemediationCommand `
        -AutoInstallable $false `
        -PackageManager '' `
        -InstallCommand @() `
        -SuggestedCommands @($MsvcState.SuggestedCommands) `
        -DocsUrl $MsvcState.DocsUrl `
        -DownloadUrl $MsvcState.DownloadUrl `
        -ManualReason $MsvcState.ManualReason
}

function Get-AgentToolDoctorResult {
    [CmdletBinding()]
    param()

    $results = New-Object System.Collections.Generic.List[object]

    foreach ($spec in Get-AgentCommandToolSpec) {
        if ($spec.Id -eq 'vcpkg') {
            $results.Add((Test-AgentVcpkgTool -Spec $spec))
            continue
        }

        $results.Add((Test-AgentCommandTool -Spec $spec))
    }

    $msvc = Test-AgentMsvcDevShell
    $results.Add($msvc)
    $results.Add((New-AgentMsvcProvidedToolResult -Id 'cl' -MsvcState $msvc))
    $results.Add((New-AgentMsvcProvidedToolResult -Id 'link' -MsvcState $msvc))

    return @($results.ToArray())
}

function Test-AgentToolDoctorPassed {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object[]] $Result
    )

    $blockingStatuses = @(
        'missing',
        'partial',
        'available-not-active',
        'missing-workload',
        'blocked',
        'manual',
        'error'
    )

    $blocking = @(
        $Result |
            Where-Object { $_.Required -and $_.Status -in $blockingStatuses }
    )

    return $blocking.Count -eq 0
}

function Format-AgentCommandLine {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string[]] $Command
    )

    return @(
        foreach ($part in $Command) {
            if ($part -match '[\s"`]') {
                '"' + $part.Replace('"', '\"') + '"'
                continue
            }

            $part
        }
    ) -join ' '
}

function Get-AgentAutoInstallCandidate {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object[]] $Result
    )

    return @(
        $Result |
            Where-Object {
                $_.Required -and
                $_.AutoInstallable -and
                $_.PackageManager -eq 'winget' -and
                $_.Status -in @('missing', 'error') -and
                $_.InstallCommand.Count -gt 0
            }
    )
}

function Get-AgentManualActionCandidate {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object[]] $Result
    )

    return @(
        $Result |
            Where-Object {
                $_.Required -and
                -not $_.AutoInstallable -and
                $_.Status -ne 'found' -and
                $_.Status -ne 'blocked' -and
                (
                    -not [string]::IsNullOrWhiteSpace($_.InstallHint) -or
                    $_.SuggestedCommands.Count -gt 0 -or
                    -not [string]::IsNullOrWhiteSpace($_.DocsUrl) -or
                    -not [string]::IsNullOrWhiteSpace($_.DownloadUrl)
                )
            }
    )
}

function New-AgentToolInstallResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Tool,

        [Parameter(Mandatory = $true)]
        [string] $Status,

        [Parameter()]
        [AllowEmptyString()]
        [string] $Detail = ''
    )

    return [pscustomobject]@{
        Id = $Tool.Id
        Name = $Tool.Name
        Status = $Status
        Detail = $Detail
    }
}

function Install-AgentWingetTool {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Tool
    )

    $winget = Get-Command winget -ErrorAction SilentlyContinue

    if ($null -eq $winget) {
        return New-AgentToolInstallResult -Tool $Tool -Status 'error' -Detail 'winget is not available on PATH.'
    }

    $installCommand = @($Tool.InstallCommand)

    if ($installCommand.Count -lt 2 -or $installCommand[0] -ne 'winget') {
        return New-AgentToolInstallResult -Tool $Tool -Status 'error' -Detail "Unsupported install command: $(Format-AgentCommandLine -Command $installCommand)"
    }

    $arguments = @($installCommand | Select-Object -Skip 1)
    $rendered = Format-AgentCommandLine -Command $installCommand

    if (-not $PSCmdlet.ShouldProcess($Tool.Id, $rendered)) {
        return New-AgentToolInstallResult -Tool $Tool -Status 'would-install' -Detail $rendered
    }

    $result = Invoke-DotfilesExternalCommand `
        -FilePath $winget.Source `
        -ArgumentList $arguments `
        -OutputMode Inherit `
        -TimeoutSeconds 1800

    if ($result.TimedOut -or $result.ExitCode -ne 0) {
        $detail = Format-DotfilesExternalCommandFailureDetail `
            -CommandName 'winget' `
            -ExitCode $result.ExitCode `
            -TimedOut $result.TimedOut `
            -StartFailed $result.StartFailed `
            -StartError $result.StartError `
            -TimeoutSeconds 1800 `
            -StdOutTail $result.StdOutTail `
            -StdErrTail $result.StdErrTail

        return New-AgentToolInstallResult -Tool $Tool -Status 'error' -Detail $detail
    }

    return New-AgentToolInstallResult -Tool $Tool -Status 'installed' -Detail $rendered
}

function Install-AgentAutoInstallableTools {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [object[]] $Tool
    )

    return @(
        foreach ($item in $Tool) {
            switch ($item.PackageManager) {
                'winget' {
                    Install-AgentWingetTool -Tool $item -WhatIf:$WhatIfPreference
                    continue
                }

                default {
                    New-AgentToolInstallResult -Tool $item -Status 'manual' -Detail "Unsupported package manager '$($item.PackageManager)'."
                }
            }
        }
    )
}
