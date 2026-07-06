# ----- WezTerm dragon pet control -----

$global:DragonPetEnabled = $true

function Set-WezTermUserVar {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [string] $Value
    )

    $esc = [char]27
    $encoded = [Convert]::ToBase64String(
        [System.Text.Encoding]::UTF8.GetBytes($Value)
    )

    [Console]::Write("$esc]1337;SetUserVar=$Name=$encoded`a")
}

function pet {
    param(
        [Parameter(Position = 0)]
        [ValidateSet('on', 'off', 'toggle', 'status')]
        [string] $Command = 'status'
    )

    switch ($Command) {
        'on' {
            $global:DragonPetEnabled = $true
            Set-WezTermUserVar -Name 'dragon_pet_enabled' -Value 'on'
            Write-Host 'dragon pet: on'
        }

        'off' {
            $global:DragonPetEnabled = $false
            Set-WezTermUserVar -Name 'dragon_pet_enabled' -Value 'off'
            Write-Host 'dragon pet: off'
        }

        'toggle' {
            if ($global:DragonPetEnabled) {
                pet off
            }
            else {
                pet on
            }
        }

        'status' {
            if ($global:DragonPetEnabled) {
                Write-Host 'dragon pet: on'
            }
            else {
                Write-Host 'dragon pet: off'
            }
        }
    }
}

function pet-on {
    pet on
}

function pet-off {
    pet off
}

function pet-toggle {
    pet toggle
}
