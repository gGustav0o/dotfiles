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

function Send-DragonPetCommandEvent {
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('wake', 'happy', 'eat', 'fire', 'spark', 'panic')]
        [string] $Name
    )

    $script:DragonPetCommandSeq = [int]($script:DragonPetCommandSeq + 1)
    Set-WezTermUserVar -Name 'dragon_event' -Value "pet_$Name|$script:DragonPetCommandSeq|$(Get-Date -Format o)"
}

function pet {
    param(
        [Parameter(Position = 0)]
        [ValidateSet('on', 'off', 'toggle', 'status', 'wake', 'happy', 'eat', 'fire', 'spark', 'panic')]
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

        { $_ -in @('wake', 'happy', 'eat', 'fire', 'spark', 'panic') } {
            Send-DragonPetCommandEvent -Name $Command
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
