<#
.SYNOPSIS
Installs this repository as live terminal dotfiles.

.DESCRIPTION
Creates live links from the user's configuration locations to this repository
and adds a managed loader block to the current PowerShell profile.

The installer is conservative by default. Existing targets are not replaced
unless -Force is provided. All filesystem write operations support -WhatIf.

.PARAMETER Force
Backs up conflicting existing targets and replaces them with links to this
repository. Directory configuration targets are moved to timestamped backups.
The PowerShell profile is copied to a timestamped backup before a loader block
is appended.

.PARAMETER SkipPowerShellProfile
Skips creation or update of the PowerShell profile loader block.

.PARAMETER ReplacePowerShellProfile
Replaces the current PowerShell profile with a minimal managed loader after
copying the existing profile to a timestamped backup. Use this when the active
profile already contains stale copied dotfiles and should become only an
entrypoint into this repository.

.EXAMPLE
pwsh -NoLogo -NoProfile -File scripts\install.ps1 -WhatIf

Shows the planned installation without changing files.

.EXAMPLE
pwsh -NoLogo -NoProfile -File scripts\install.ps1 -Force

Installs the live links and updates the PowerShell profile loader, backing up
conflicting targets first.

.EXAMPLE
pwsh -NoLogo -NoProfile -File scripts\install.ps1 -Force -SkipPowerShellProfile

Installs linked terminal config directories without touching the PowerShell
profile.

.EXAMPLE
pwsh -NoLogo -NoProfile -File scripts\install.ps1 -ReplacePowerShellProfile

Backs up the current PowerShell profile and replaces it with only the managed
loader block.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter()]
    [switch] $Force,

    [Parameter()]
    [switch] $SkipPowerShellProfile,

    [Parameter()]
    [switch] $ReplacePowerShellProfile,

    [Parameter()]
    [Alias('Profile')]
    [string] $ExtensionProfile = 'Default',

    [Parameter()]
    [string[]] $IncludeExtension = @(),

    [Parameter()]
    [string[]] $ExcludeExtension = @()
)

Set-StrictMode -Version Latest

if ($SkipPowerShellProfile -and $ReplacePowerShellProfile) {
    throw '-SkipPowerShellProfile and -ReplacePowerShellProfile cannot be used together.'
}

$scriptRoot = $PSScriptRoot
$repoRoot = Split-Path -Parent $scriptRoot
$linksLibrary = Join-Path $scriptRoot 'lib\links.ps1'
$pathsLibrary = Join-Path $scriptRoot 'lib\paths.ps1'
$extensionsLibrary = Join-Path $scriptRoot 'lib\extensions.ps1'
$progressLibrary = Join-Path $scriptRoot 'lib\progress.ps1'

. $linksLibrary
. $pathsLibrary
. $extensionsLibrary
. $progressLibrary

function New-InstallResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [string] $Status,

        [string] $Target,

        [string] $Detail
    )

    return [pscustomobject]@{
        Name   = $Name
        Status = $Status
        Target = $Target
        Detail = $Detail
    }
}

function Test-InstallCommand {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter()]
        [switch] $Required
    )

    $command = Get-Command $Name -ErrorAction SilentlyContinue
    $status = if ($command) { 'found' } elseif ($Required) { 'missing' } else { 'optional-missing' }
    $detail = if ($command) { $command.Source } elseif ($Required) { 'Required for the configured terminal setup.' } else { 'Optional convenience dependency.' }

    return New-InstallResult -Name $Name -Status $status -Target $null -Detail $detail
}

function Test-InstallModule {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter()]
        [switch] $Required
    )

    $module = Get-Module -ListAvailable -Name $Name | Select-Object -First 1
    $status = if ($module) { 'found' } elseif ($Required) { 'missing' } else { 'optional-missing' }
    $detail = if ($module) { $module.Path } elseif ($Required) { 'Required PowerShell module is missing.' } else { 'Optional PowerShell module is missing.' }

    return New-InstallResult -Name $Name -Status $status -Target $null -Detail $detail
}

function Escape-PowerShellSingleQuotedString {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Value
    )

    return $Value.Replace("'", "''")
}

function Escape-LuaSingleQuotedString {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Value
    )

    return $Value.Replace('\', '/').Replace("'", "\'")
}

function New-WezTermLoaderContent {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $SourceConfig,

        [Parameter(Mandatory = $true)]
        [string] $SourceDirectory
    )

    $escapedConfig = Escape-LuaSingleQuotedString -Value $SourceConfig
    $escapedDirectory = Escape-LuaSingleQuotedString -Value $SourceDirectory
    $lineEnding = [Environment]::NewLine

    return @(
        '-- >>> dotfiles managed wezterm loader >>>'
        '-- This file is managed by dotfiles/scripts/install.ps1.'
        "local wezterm = require 'wezterm'"
        "wezterm.GLOBAL.dotfiles_wezterm_config_dir = '$escapedDirectory'"
        "return dofile('$escapedConfig')"
        '-- <<< dotfiles managed wezterm loader <<<'
    ) -join $lineEnding
}

function Set-WezTermConfigLoader {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string] $SourceConfig,

        [Parameter(Mandatory = $true)]
        [string] $SourceDirectory,

        [Parameter(Mandatory = $true)]
        [string] $TargetConfig,

        [Parameter()]
        [switch] $Force
    )

    $sourceFull = Resolve-DotfilesFullPath -Path $SourceConfig
    $sourceDirectoryFull = Resolve-DotfilesFullPath -Path $SourceDirectory
    $targetFull = Resolve-DotfilesFullPath -Path $TargetConfig

    $sourceState = Get-DotfilesPathState -Path $sourceFull

    if ($null -ne $sourceState.Error) {
        return New-InstallResult -Name 'WezTerm entrypoint' -Status 'error' -Target $targetFull -Detail "Cannot inspect repository WezTerm config: $($sourceState.Error)"
    }

    if (-not $sourceState.Exists) {
        return New-InstallResult -Name 'WezTerm entrypoint' -Status 'missing-source' -Target $targetFull -Detail 'Repository WezTerm config does not exist.'
    }

    if (Test-DotfilesSamePath -Left $sourceFull -Right $targetFull) {
        return New-InstallResult -Name 'WezTerm entrypoint' -Status 'exists' -Target $targetFull -Detail 'Active WezTerm config already points at the repository file.'
    }

    $loaderContent = New-WezTermLoaderContent -SourceConfig $sourceFull -SourceDirectory $sourceDirectoryFull
    $beginMarker = '-- >>> dotfiles managed wezterm loader >>>'
    $endMarker = '-- <<< dotfiles managed wezterm loader <<<'

    $parentResult = New-DotfilesParentDirectory -Name 'WezTerm entrypoint parent' -Path $targetFull -WhatIf:$WhatIfPreference

    if ($parentResult.Status -eq 'error') {
        return New-InstallResult -Name 'WezTerm entrypoint' -Status 'error' -Target $targetFull -Detail "Cannot prepare parent directory: $($parentResult.Detail)"
    }

    $targetState = Get-DotfilesPathState -Path $targetFull

    if ($null -ne $targetState.Error) {
        return New-InstallResult -Name 'WezTerm entrypoint' -Status 'error' -Target $targetFull -Detail "Cannot inspect active WezTerm config: $($targetState.Error)"
    }

    if (-not $targetState.Exists) {
        if ($PSCmdlet.ShouldProcess($targetFull, 'Create WezTerm config loader')) {
            try {
                Set-Content -LiteralPath $targetFull -Value ($loaderContent + [Environment]::NewLine) -Encoding utf8 -ErrorAction Stop
            }
            catch {
                return New-InstallResult -Name 'WezTerm entrypoint' -Status 'error' -Target $targetFull -Detail "Cannot create active WezTerm loader: $($_.Exception.Message)"
            }
        }

        return New-InstallResult -Name 'WezTerm entrypoint' -Status 'created' -Target $targetFull -Detail 'Created active WezTerm loader.'
    }

    $targetItem = $targetState.Item

    if ($targetItem.PSIsContainer) {
        return New-InstallResult -Name 'WezTerm entrypoint' -Status 'conflict' -Target $targetFull -Detail 'Active WezTerm config path is a directory.'
    }

    try {
        $content = Get-Content -LiteralPath $targetFull -Raw -ErrorAction Stop
    }
    catch {
        return New-InstallResult -Name 'WezTerm entrypoint' -Status 'error' -Target $targetFull -Detail "Cannot read active WezTerm config: $($_.Exception.Message)"
    }

    if ($content.TrimEnd() -eq $loaderContent) {
        return New-InstallResult -Name 'WezTerm entrypoint' -Status 'exists' -Target $targetFull -Detail 'Loader file is already current.'
    }

    $pattern = '(?s)' + [regex]::Escape($beginMarker) + '.*?' + [regex]::Escape($endMarker)

    if ($content -match $pattern) {
        $updated = [regex]::Replace($content, $pattern, [System.Text.RegularExpressions.MatchEvaluator] { param($match) $loaderContent }, 1)

        if ($PSCmdlet.ShouldProcess($targetFull, 'Update managed WezTerm loader')) {
            try {
                Set-Content -LiteralPath $targetFull -Value $updated -NoNewline -Encoding utf8 -ErrorAction Stop
            }
            catch {
                return New-InstallResult -Name 'WezTerm entrypoint' -Status 'error' -Target $targetFull -Detail "Cannot update managed WezTerm loader: $($_.Exception.Message)"
            }
        }

        return New-InstallResult -Name 'WezTerm entrypoint' -Status 'updated' -Target $targetFull -Detail 'Updated managed WezTerm loader.'
    }

    if (-not $Force) {
        return New-InstallResult -Name 'WezTerm entrypoint' -Status 'conflict' -Target $targetFull -Detail 'Active WezTerm config exists. Re-run with -Force to back it up and replace it with a loader.'
    }

    try {
        $backupPath = Backup-DotfilesPath -Path $targetFull -WhatIf:$WhatIfPreference
    }
    catch {
        return New-InstallResult -Name 'WezTerm entrypoint' -Status 'error' -Target $targetFull -Detail $_.Exception.Message
    }

    if ($PSCmdlet.ShouldProcess($targetFull, 'Create WezTerm config loader after backup')) {
        try {
            Set-Content -LiteralPath $targetFull -Value ($loaderContent + [Environment]::NewLine) -Encoding utf8 -ErrorAction Stop
        }
        catch {
            return New-InstallResult -Name 'WezTerm entrypoint' -Status 'error' -Target $targetFull -Detail "Cannot create active WezTerm loader after backup: $($_.Exception.Message)"
        }
    }

    return New-InstallResult -Name 'WezTerm entrypoint' -Status 'updated' -Target $targetFull -Detail "Moved existing config to $backupPath and created loader."
}
function Set-PowerShellProfileLoader {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string] $SourceProfile,

        [Parameter(Mandatory = $true)]
        [string] $TargetProfile,

        [Parameter()]
        [switch] $Replace
    )

    $sourceFull = Resolve-DotfilesFullPath -Path $SourceProfile
    $targetFull = Resolve-DotfilesFullPath -Path $TargetProfile

    $sourceState = Get-DotfilesPathState -Path $sourceFull

    if ($null -ne $sourceState.Error) {
        return New-InstallResult -Name 'PowerShell profile' -Status 'error' -Target $targetFull -Detail "Cannot inspect repository profile: $($sourceState.Error)"
    }

    if (-not $sourceState.Exists) {
        return New-InstallResult -Name 'PowerShell profile' -Status 'missing-source' -Target $targetFull -Detail 'Repository profile does not exist.'
    }

    if (Test-DotfilesSamePath -Left $sourceFull -Right $targetFull) {
        return New-InstallResult -Name 'PowerShell profile' -Status 'exists' -Target $targetFull -Detail 'Profile already points at the repository file.'
    }

    $beginMarker = '# >>> dotfiles managed profile loader >>>'
    $endMarker = '# <<< dotfiles managed profile loader <<<'
    $escapedSource = Escape-PowerShellSingleQuotedString -Value $sourceFull
    $lineEnding = [Environment]::NewLine
    $loaderBlock = @(
        $beginMarker
        '# This block is managed by dotfiles/scripts/install.ps1.'
        ". '$escapedSource'"
        $endMarker
    ) -join $lineEnding

    $parentResult = New-DotfilesParentDirectory -Name 'PowerShell profile parent' -Path $targetFull -WhatIf:$WhatIfPreference

    if ($parentResult.Status -eq 'error') {
        return New-InstallResult -Name 'PowerShell profile' -Status 'error' -Target $targetFull -Detail "Cannot prepare parent directory: $($parentResult.Detail)"
    }

    $targetState = Get-DotfilesPathState -Path $targetFull

    if ($null -ne $targetState.Error) {
        return New-InstallResult -Name 'PowerShell profile' -Status 'error' -Target $targetFull -Detail "Cannot inspect PowerShell profile: $($targetState.Error)"
    }

    if (-not $targetState.Exists) {
        if ($PSCmdlet.ShouldProcess($targetFull, 'Create PowerShell profile loader')) {
            try {
                Set-Content -LiteralPath $targetFull -Value ($loaderBlock + $lineEnding) -Encoding utf8 -ErrorAction Stop
            }
            catch {
                return New-InstallResult -Name 'PowerShell profile' -Status 'error' -Target $targetFull -Detail "Cannot create PowerShell profile loader: $($_.Exception.Message)"
            }
        }

        return New-InstallResult -Name 'PowerShell profile' -Status 'created' -Target $targetFull -Detail 'Created loader profile.'
    }

    $targetItem = $targetState.Item

    if ($targetItem.PSIsContainer) {
        return New-InstallResult -Name 'PowerShell profile' -Status 'conflict' -Target $targetFull -Detail 'Target profile path is a directory.'
    }

    try {
        $content = Get-Content -LiteralPath $targetFull -Raw -ErrorAction Stop
    }
    catch {
        return New-InstallResult -Name 'PowerShell profile' -Status 'error' -Target $targetFull -Detail "Cannot read PowerShell profile: $($_.Exception.Message)"
    }
    $pattern = '(?s)' + [regex]::Escape($beginMarker) + '.*?' + [regex]::Escape($endMarker)

    if ($Replace) {
        if ($content.TrimEnd() -eq $loaderBlock) {
            return New-InstallResult -Name 'PowerShell profile' -Status 'exists' -Target $targetFull -Detail 'Profile is already a minimal managed loader.'
        }

        try {
            $backupPath = Copy-DotfilesFileBackup -Path $targetFull -WhatIf:$WhatIfPreference
        }
        catch {
            return New-InstallResult -Name 'PowerShell profile' -Status 'error' -Target $targetFull -Detail $_.Exception.Message
        }

        if ($PSCmdlet.ShouldProcess($targetFull, 'Replace PowerShell profile with managed loader')) {
            try {
                Set-Content -LiteralPath $targetFull -Value ($loaderBlock + $lineEnding) -NoNewline -Encoding utf8 -ErrorAction Stop
            }
            catch {
                return New-InstallResult -Name 'PowerShell profile' -Status 'error' -Target $targetFull -Detail "Cannot replace PowerShell profile: $($_.Exception.Message)"
            }
        }

        return New-InstallResult -Name 'PowerShell profile' -Status 'updated' -Target $targetFull -Detail "Copied existing profile to $backupPath and replaced it with a managed loader."
    }

    if ($content -match $pattern) {
        $updated = [regex]::Replace($content, $pattern, [System.Text.RegularExpressions.MatchEvaluator] { param($match) $loaderBlock }, 1)

        if ($updated -eq $content) {
            return New-InstallResult -Name 'PowerShell profile' -Status 'exists' -Target $targetFull -Detail 'Loader block is already current.'
        }

        if ($PSCmdlet.ShouldProcess($targetFull, 'Update managed PowerShell profile loader block')) {
            try {
                Set-Content -LiteralPath $targetFull -Value $updated -NoNewline -Encoding utf8 -ErrorAction Stop
            }
            catch {
                return New-InstallResult -Name 'PowerShell profile' -Status 'error' -Target $targetFull -Detail "Cannot update PowerShell profile loader block: $($_.Exception.Message)"
            }
        }

        return New-InstallResult -Name 'PowerShell profile' -Status 'updated' -Target $targetFull -Detail 'Updated managed loader block.'
    }

    try {
        $backupPath = Copy-DotfilesFileBackup -Path $targetFull -WhatIf:$WhatIfPreference
    }
    catch {
        return New-InstallResult -Name 'PowerShell profile' -Status 'error' -Target $targetFull -Detail $_.Exception.Message
    }

    $nextContent = $content.TrimEnd() + $lineEnding + $lineEnding + $loaderBlock + $lineEnding

    if ($PSCmdlet.ShouldProcess($targetFull, 'Append PowerShell profile loader')) {
        try {
            Set-Content -LiteralPath $targetFull -Value $nextContent -NoNewline -Encoding utf8 -ErrorAction Stop
        }
        catch {
            return New-InstallResult -Name 'PowerShell profile' -Status 'error' -Target $targetFull -Detail "Cannot append PowerShell profile loader: $($_.Exception.Message)"
        }
    }

    return New-InstallResult -Name 'PowerShell profile' -Status 'updated' -Target $targetFull -Detail "Copied existing profile to $backupPath and appended loader block."
}

function Set-WezTermGeneratedPathModule {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string] $RepositoryRoot
    )

    try {
        $result = Set-DotfilesWezTermSourcePathModule -RepositoryRoot $RepositoryRoot -WhatIf:$WhatIfPreference

        return New-InstallResult `
            -Name 'WezTerm path data' `
            -Status $result.Status `
            -Target $result.Path `
            -Detail $result.Detail
    }
    catch {
        $target = Get-DotfilesWezTermSourcePathModulePath -RepositoryRoot $RepositoryRoot

        return New-InstallResult `
            -Name 'WezTerm path data' `
            -Status 'error' `
            -Target $target `
            -Detail $_.Exception.Message
    }
}

$installResults = New-Object System.Collections.Generic.List[object]
$dependencyResults = New-Object System.Collections.Generic.List[object]

$extensionCatalog = Get-DotfilesExtensionCatalog -RepositoryRoot $repoRoot
$extensionSelection = Resolve-DotfilesExtensionSelection `
    -Catalog $extensionCatalog `
    -Profile $ExtensionProfile `
    -IncludeExtension $IncludeExtension `
    -ExcludeExtension $ExcludeExtension

foreach ($dependencyResult in Get-DotfilesExtensionDependencyResults -Catalog $extensionCatalog -Selection $extensionSelection) {
    $dependencyResults.Add($dependencyResult)
}

$paths = Get-DotfilesPathSet -RepositoryRoot $repoRoot

$installResults.Add((Set-WezTermGeneratedPathModule -RepositoryRoot $repoRoot -WhatIf:$WhatIfPreference))
$installResults.Add((New-DotfilesDirectory -Name 'Config root' -Path $paths.Install.ConfigRoot -WhatIf:$WhatIfPreference))

$installResults.Add((New-DotfilesLink -Name 'WezTerm config' -Source $paths.Source.WezTerm -Target $paths.Install.WezTerm -Kind Directory -Force:$Force -WhatIf:$WhatIfPreference))
$installResults.Add((Set-WezTermConfigLoader -SourceConfig $paths.Source.WezTermConfig -SourceDirectory $paths.Source.WezTerm -TargetConfig $paths.Install.WezTermEntrypoint -Force:$Force -WhatIf:$WhatIfPreference))
$installResults.Add((New-DotfilesLink -Name 'Oh My Posh config' -Source $paths.Source.OhMyPosh -Target $paths.Install.OhMyPosh -Kind Directory -Force:$Force -WhatIf:$WhatIfPreference))

if ($SkipPowerShellProfile) {
    $installResults.Add((New-InstallResult -Name 'PowerShell profile' -Status 'skipped' -Target $paths.Install.PowerShellProfile -Detail 'Skipped by -SkipPowerShellProfile.'))
}
else {
    $installResults.Add((Set-PowerShellProfileLoader -SourceProfile $paths.Source.PowerShellProfile -TargetProfile $paths.Install.PowerShellProfile -Replace:$ReplacePowerShellProfile -WhatIf:$WhatIfPreference))
}

Write-Host ''
Write-Host "Dependency check ($($extensionSelection.Profile))"
Write-DotfilesResultTable `
    -Results @($dependencyResults.ToArray()) `
    -Columns Name, Status, Detail `
    -StatusForegroundColors @{
        missing            = [System.ConsoleColor]::Red
        'optional-missing' = [System.ConsoleColor]::DarkYellow
    }

Write-Host ''
Write-Host 'Install results'
Write-DotfilesResultTable `
    -Results @($installResults.ToArray()) `
    -Columns Name, Status, Target, Detail `
    -StatusForegroundColors @{
        conflict         = [System.ConsoleColor]::Red
        error            = [System.ConsoleColor]::Red
        'missing-source' = [System.ConsoleColor]::Red
        'invalid-source' = [System.ConsoleColor]::Red
    }

$missingRequired = @($dependencyResults | Where-Object { $_.Status -eq 'missing' })
$blockingInstallResults = @($installResults | Where-Object { $_.Status -in @('conflict', 'error') })

if ($missingRequired.Count -gt 0 -or $blockingInstallResults.Count -gt 0) {
    exit 1
}
