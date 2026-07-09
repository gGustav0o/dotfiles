# ----- WezTerm system status publisher -----

function Test-DotfilesSystemStatusPublisherEnabled {
    if (-not (Test-DotfilesWezTermSession)) {
        return $false
    }

    if ($env:DOTFILES_NO_SYSTEM_STATUS -eq '1' -or $env:DOTFILES_NO_TEMPERATURE -eq '1') {
        return $false
    }

    return $true
}

function Publish-DotfilesCpuTemperature {
    param(
        [Parameter(Mandatory = $true)]
        [string] $ProbeScript
    )

    try {
        . $ProbeScript

        $temperature = Get-DotfilesCpuTemperatureSample
        $payload = if ($null -eq $temperature) {
            ''
        }
        else {
            "$temperature|$(Get-Date -Format o)|powershell"
        }

        Set-DotfilesWezTermUserVar -Name 'dotfiles_cpu_temperature' -Value $payload
    }
    catch {
        Write-DotfilesDebug -Component 'system-status' -Message $_.Exception.Message
    }
}

function Stop-DotfilesSystemStatusPublisher {
    Invoke-DotfilesOptional -Component 'system-status' -Script {
        $subscribers = @(
            Get-EventSubscriber -SourceIdentifier 'Dotfiles.SystemStatus.CpuTemperature' -ErrorAction SilentlyContinue
        )

        foreach ($subscriber in $subscribers) {
            $actionJob = $subscriber.Action
            Unregister-Event -SubscriptionId $subscriber.SubscriptionId -ErrorAction SilentlyContinue

            if ($null -ne $actionJob) {
                Remove-Job -Job $actionJob -Force -ErrorAction SilentlyContinue
            }
        }

        if ($null -ne $global:DotfilesSystemStatusTimer) {
            $global:DotfilesSystemStatusTimer.Stop()
            $global:DotfilesSystemStatusTimer.Dispose()
            $global:DotfilesSystemStatusTimer = $null
        }

        $global:DotfilesSystemStatusSubscriber = $null
    }
}

function Start-DotfilesSystemStatusPublisher {
    param(
        [Parameter()]
        [ValidateRange(5, 3600)]
        [int] $IntervalSeconds = 30,

        [Parameter()]
        [ValidateRange(1, 3600)]
        [int] $InitialDelaySeconds = 1
    )

    if (-not (Test-DotfilesSystemStatusPublisherEnabled)) {
        return
    }

    if ($null -ne $global:DotfilesSystemStatusTimer) {
        return
    }

    Stop-DotfilesSystemStatusPublisher

    $probeScript = $global:DotfilesPaths.CpuTemperatureProbe

    if (-not (Test-Path -LiteralPath $probeScript)) {
        Write-DotfilesDebug -Component 'system-status' -Message "CPU temperature probe is missing: $probeScript"
        return
    }

    Invoke-DotfilesOptional -Component 'system-status' -Script {
        $timer = [System.Timers.Timer]::new([Math]::Max($InitialDelaySeconds, 1) * 1000)
        $timer.AutoReset = $true
        $messageData = [pscustomobject]@{
            ProbeScript     = $probeScript
            IntervalSeconds = $IntervalSeconds
        }

        $subscriber = Register-ObjectEvent `
            -InputObject $timer `
            -EventName Elapsed `
            -SourceIdentifier 'Dotfiles.SystemStatus.CpuTemperature' `
            -MessageData $messageData `
            -Action {
                try {
                    $probe = $Event.MessageData.ProbeScript
                    $interval = [int] $Event.MessageData.IntervalSeconds

                    if ($Event.Sender.Interval -ne ($interval * 1000)) {
                        $Event.Sender.Interval = $interval * 1000
                    }

                    . $probe

                    $temperature = Get-DotfilesCpuTemperatureSample
                    $payload = if ($null -eq $temperature) {
                        ''
                    }
                    else {
                        "$temperature|$(Get-Date -Format o)|powershell"
                    }

                    $escape = [char]27
                    $bel = [char]7
                    $encoded = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($payload))
                    [Console]::Out.Write($escape + "]1337;SetUserVar=dotfiles_cpu_temperature=" + $encoded + $bel)
                }
                catch {
                    if ($env:DOTFILES_DEBUG -eq '1') {
                        Write-Warning "dotfiles[system-status]: $($_.Exception.Message)"
                    }
                }
            }

        $global:DotfilesSystemStatusTimer = $timer
        $global:DotfilesSystemStatusSubscriber = $subscriber
        $timer.Start()
    }
}

Invoke-DotfilesOptional -Component 'system-status' -Script {
    Start-DotfilesSystemStatusPublisher
}
