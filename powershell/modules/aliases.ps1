# ----- Configured command aliases -----

$script:DotfilesCommandAliases = @{}

function Get-DotfilesAliasConfigPath {
    [CmdletBinding()]
    param()

    if (-not [string]::IsNullOrWhiteSpace($env:DOTFILES_ALIASES_CONFIG)) {
        return $env:DOTFILES_ALIASES_CONFIG
    }

    return Join-Path $global:DotfilesPaths.PowerShell 'aliases.json'
}

function ConvertTo-DotfilesAliasArray {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [object] $Value
    )

    if ($null -eq $Value) {
        return @()
    }

    if ($Value -is [array]) {
        return @($Value)
    }

    return @($Value)
}

function Resolve-DotfilesAliasArgument {
    [CmdletBinding()]
    param(
        [Parameter()]
        [AllowNull()]
        [object] $Argument
    )

    if ($Argument -isnot [string]) {
        return $Argument
    }

    $resolved = $Argument
    $homePath = [Environment]::GetFolderPath([Environment+SpecialFolder]::UserProfile)
    $tokens = @{
        DotfilesRoot = $global:DotfilesPaths.Root
        PowerShell   = $global:DotfilesPaths.PowerShell
        Scripts      = $global:DotfilesPaths.Scripts
        WezTerm      = $global:DotfilesPaths.WezTerm
        OhMyPosh     = $global:DotfilesPaths.OhMyPosh
        Home         = $homePath
    }

    foreach ($token in $tokens.Keys) {
        $resolved = $resolved.Replace("{$token}", [string] $tokens[$token])
    }

    if ($resolved -eq '~') {
        return $homePath
    }

    if ($resolved.StartsWith('~/') -or $resolved.StartsWith('~\')) {
        return Join-Path $homePath $resolved.Substring(2)
    }

    return $resolved
}

function Test-DotfilesAliasName {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name
    )

    return $Name -match '^[A-Za-z][A-Za-z0-9_-]*$'
}

function Read-DotfilesAliasConfig {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        Write-DotfilesDebug -Component 'aliases' -Message "Alias config is missing: $Path"
        return @()
    }

    try {
        $config = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        Write-DotfilesDebug -Component 'aliases' -Message "Cannot read alias config '$Path': $($_.Exception.Message)"
        return @()
    }

    return @(ConvertTo-DotfilesAliasArray -Value $config.Aliases)
}

function Invoke-DotfilesCommandAlias {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter()]
        [object[]] $Arguments = @()
    )

    if (-not $script:DotfilesCommandAliases.ContainsKey($Name)) {
        throw "Unknown dotfiles command alias: $Name"
    }

    $alias = $script:DotfilesCommandAliases[$Name]
    $command = [string] $alias.Command
    $configuredArguments = @(ConvertTo-DotfilesAliasArray -Value $alias.Arguments)
    $extraArguments = @(ConvertTo-DotfilesAliasArray -Value $Arguments)
    $resolvedArguments = @(
        foreach ($argument in $configuredArguments) {
            Resolve-DotfilesAliasArgument -Argument $argument
        }
    )

    & $command @resolvedArguments @extraArguments
}

function Register-DotfilesCommandAlias {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object] $Alias
    )

    $name = [string] $Alias.Name
    $command = [string] $Alias.Command
    $enabled = if ($null -eq $Alias.Enabled) { $true } else { [bool] $Alias.Enabled }
    $force = if ($null -eq $Alias.Force) { $false } else { [bool] $Alias.Force }

    if (-not $enabled) {
        return
    }

    if ([string]::IsNullOrWhiteSpace($name) -or -not (Test-DotfilesAliasName -Name $name)) {
        Write-DotfilesDebug -Component 'aliases' -Message "Skipping invalid alias name: '$name'"
        return
    }

    if ([string]::IsNullOrWhiteSpace($command)) {
        Write-DotfilesDebug -Component 'aliases' -Message "Skipping alias '$name' because Command is empty."
        return
    }

    $existingCommand = Get-Command -Name $name -ErrorAction SilentlyContinue

    if ($null -ne $existingCommand -and -not $force) {
        Write-DotfilesDebug -Component 'aliases' -Message "Skipping alias '$name' because command already exists as $($existingCommand.CommandType). Set Force=true in aliases.json to override."
        return
    }

    if ($force) {
        Remove-Item -LiteralPath "Alias:$name" -Force -ErrorAction SilentlyContinue
    }

    $script:DotfilesCommandAliases[$name] = $Alias
    $escapedName = $name.Replace("'", "''")
    $functionBody = [scriptblock]::Create("
param(
    [Parameter(ValueFromRemainingArguments = `$true)]
    [object[]] `$AliasArguments
)

Invoke-DotfilesCommandAlias -Name '$escapedName' -Arguments `$AliasArguments
")

    Set-Item -LiteralPath "function:\global:$name" -Value $functionBody -Force
}

function Register-DotfilesCommandAliases {
    [CmdletBinding()]
    param(
        [Parameter()]
        [string] $Path = (Get-DotfilesAliasConfigPath)
    )

    foreach ($alias in Read-DotfilesAliasConfig -Path $Path) {
        Register-DotfilesCommandAlias -Alias $alias
    }
}

Register-DotfilesCommandAliases
